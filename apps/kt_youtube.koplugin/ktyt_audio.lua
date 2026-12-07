-- kt_youtube sound through Bluetooth headphones.
--
-- The Clara Colour has no sound card; audio only goes out over Bluetooth, through GStreamer's
-- "mtkbtmwrpcaudiosink" (the Bluedroid A2DP sink Nickel's audiobook player uses). Chromium only knows ALSA, so:
--   Chromium --(ALSA: plug -> file plugin, raw S16LE 48 kHz stereo)--> FIFO --> gst-launch-1.0 (rawaudioparse
--   ! audioconvert ! audioresample ! mtkbtmwrpcaudiosink) --> headphones
-- The FIFO's blocking writes pace Chromium in real time (its media clock follows the audio clock).
-- gst-launch exits whenever Chromium closes its audio stream (pause, next video), so a small detached shell
-- loop restarts it while the flag file exists; stop() removes the flag and kills the loop's process group.
--
-- SAFETY: whether headphones are connected is read from the Bluetooth daemon only when the radio stack is
-- already up (see kt_bluetooth: calling the daemon on a cold radio can kernel-panic MTK Kobos).
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local C = ffi.C
pcall(ffi.cdef, [[ int mkfifo(const char *, unsigned int); ]])
pcall(ffi.cdef, [[ int getpid(void); ]])
require("ffi/posix_h")

local A = {}
A.FIFO = "/tmp/kt-yt-audio.fifo"
A.CONF = "/tmp/kt-yt-alsa.conf"
A.FLAG = "/tmp/kt-yt-audio.on"
A.PID = "/tmp/kt-yt-audio.pid"
A.LOG = "/tmp/kt-yt-audio.log"
A.LAUNCHER = "/tmp/kt-yt-chromium-audio.sh"
A.DELAY = "/tmp/kt-yt-audio.delay" -- bytes of silence played before the sound (lip sync), read at each gst (re)start
A.RATE, A.CHANNELS = 48000, 2

local function readf(p, n)
    local f = io.open(p, "rb"); if not f then return nil end
    local d = f:read(n or "*a"); f:close(); return d
end
local function writef(p, s)
    local f = io.open(p, "wb"); if not f then return false end
    f:write(s); f:close(); return true
end

-- testing hooks: KT_YT_SOUND=1 skips the headphone check; KT_YT_AUDIO_SINK replaces the sink element
-- (e.g. "filesink location=/tmp/out.raw" on the PC); KT_BT_DBUS replaces dbus-send.
local function stackReady()
    if os.getenv("KT_BT_FAKE") == "1" then return true end
    if not (readf("/proc/modules") or ""):find("wmt_cdev_bt", 1, true) then return false end
    if not lfs.attributes("/dev/stpbt", "mode") then return false end
    local running = false
    pcall(function()
        for n in lfs.dir("/proc") do
            if n:match("^%d+$") and (readf("/proc/" .. n .. "/cmdline", 200) or ""):find("/usr/local/Kobo/mtkbtd", 1, true) then
                running = true; break
            end
        end
    end)
    return running
end

-- name of a connected Bluetooth audio device, or nil (+ reason)
function A.connectedAudio()
    if os.getenv("KT_YT_SOUND") == "1" then return "test sink" end
    if not stackReady() then return nil, "Bluetooth is off" end
    local p = io.popen((os.getenv("KT_BT_DBUS") or "dbus-send")
        .. " --system --print-reply --reply-timeout=4000 --dest=com.kobo.mtk.bluedroid / org.freedesktop.DBus.ObjectManager.GetManagedObjects 2>/dev/null")
    if not p then return nil, "D-Bus unavailable" end
    local out = p:read("*a") or ""; p:close()
    -- walk the dbus-send text line by line (same parser idea as kt_bluetooth): one record per device object
    local devs, cur, key, in_uuids = {}, nil, nil, false
    for line in out:gmatch("[^\n]+") do
        local path = line:match('^%s*object path "([^"]+)"%s*$')
        if path then
            cur = path:match("^/org/bluez/hci0/dev_[%x_]+$") and { uuids = "" } or nil
            if cur then devs[#devs + 1] = cur end
            key, in_uuids = nil, false
        elseif cur then
            local k = line:match('^%s*string "([%w]+)"%s*$')
            if in_uuids then
                local u = line:match('string "(%x+%-[%x%-]+)"')
                if u then cur.uuids = cur.uuids .. " " .. u:lower() end
                if line:match("^%s*%]") then in_uuids = false end
            elseif k then key = k
            elseif key then
                local sv = line:match('^%s*variant%s+string "(.*)"%s*$')
                local bv = line:match('^%s*variant%s+boolean (%a+)')
                if sv then cur[key] = sv; key = nil
                elseif bv then cur[key] = (bv == "true"); key = nil
                elseif line:match("^%s*variant%s+array %[") then in_uuids = (key == "UUIDs"); key = nil
                elseif line:match("^%s*variant") then key = nil end
            end
        end
    end
    local found
    local seen = {}
    for _, d in ipairs(devs) do
        local audio = d.uuids:find("0000110b", 1, true) or d.uuids:find("0000110d", 1, true) or d.uuids:find("0000111e", 1, true)
            or (type(d.Icon) == "string" and (d.Icon:find("audio") or d.Icon:find("head")))
        local nm = (type(d.Alias) == "string" and d.Alias ~= "" and d.Alias) or (type(d.Name) == "string" and d.Name ~= "" and d.Name) or "?"
        seen[#seen + 1] = nm .. (d.Connected and "[connected]" or "") .. (audio and "[audio]" or "")
        if d.Connected and audio and not found then found = nm end
    end
    A.last_scan = table.concat(seen, ", ")
    if found then return found end
    return nil, "no headphones connected"
end

-- the bundle's chromium.sh with --mute-audio removed (written to /tmp; the original stays untouched)
function A.launcher(orig)
    local s = readf(orig)
    if not s then return nil end
    s = s:gsub(" %-%-mute%-audio", "")
    if not writef(A.LAUNCHER, s) then return nil end
    return A.LAUNCHER
end

function A.alsaConf()
    return string.format([[
pcm.!default {
    type plug
    slave {
        pcm "ktfifo"
        format S16_LE
        rate %d
        channels %d
    }
}
pcm.ktfifo {
    type file
    slave.pcm { type null }
    file "%s"
    format "raw"
}
ctl.!default { type hw card 0 }
]], A.RATE, A.CHANNELS, A.FIFO)
end

function A.running() return readf(A.FLAG) ~= nil end

function A.start()
    A.stop()
    os.remove(A.FIFO)
    if C.mkfifo(A.FIFO, tonumber("600", 8)) ~= 0 then
        logger.warn("kt_youtube audio: mkfifo failed", ffi.errno())
        return false
    end
    writef(A.CONF, A.alsaConf())
    writef(A.FLAG, "1")
    local sink = os.getenv("KT_YT_AUDIO_SINK") or "mtkbtmwrpcaudiosink"
    local gst = os.getenv("KT_BT_GST") or "gst-launch-1.0"
    local pipeline = string.format(
        "{ head -c $SIL /dev/zero; cat %s; } | %s -q fdsrc fd=0 ! rawaudioparse use-sink-caps=false format=pcm pcm-format=s16le sample-rate=%d num-channels=%d"
        .. " ! audioconvert ! audioresample quality=2 ! %s",
        A.FIFO, gst, A.RATE, A.CHANNELS, sink)
    -- detached loop (own session/process group): restarts gst after every stream end, while the flag exists
    -- ...and only while KOReader is alive (a crash / kill must not leave it behind)
    local ko = C.getpid()
    -- (gst blocks inside the FIFO open while nothing plays, so a watcher kills the whole group: "kill 0")
    local loop = string.format(
        "echo $$ > %s; ( while [ -e %s ] && [ -d /proc/%d ]; do sleep 2; done; kill 0 ) & "
        .. "while [ -e %s ] && [ -d /proc/%d ]; do read SIL < %s; SIL=${SIL:-0}; %s >> %s 2>&1; sleep 1; done",
        A.PID, A.FLAG, ko, A.FLAG, ko, A.DELAY, pipeline, A.LOG)
    writef(A.LOG, "")
    os.execute(string.format("setsid sh -c '%s' </dev/null >/dev/null 2>&1 &", loop))
    logger.info("kt_youtube audio: started ->", sink)
    return true
end

-- Lip sync: hold the sound back by `sec` by playing that much silence first. Everything stays paced
-- by the real-time sink, so Chromium's FIFO writes still block and its media clock is untouched (an
-- unbounded GStreamer queue here made YouTube buffer forever). Applies at the next GStreamer start
-- (pause / seek / next video).
function A.setDelay(sec)
    sec = math.max(0, math.min(1.5, sec or 0))
    local frames = math.floor(sec * A.RATE)
    writef(A.DELAY, string.format("%d\n", frames * A.CHANNELS * 2))
end

function A.stop()
    os.remove(A.FLAG)
    local pid = tonumber(readf(A.PID) or "")
    if pid and pid > 1 then
        -- the loop is a session leader: kill its whole group (the loop + a running gst-launch)
        C.kill(-pid, 15)
        C.kill(pid, 15)
    end
    os.remove(A.PID)
    os.remove(A.FIFO)
end

return A
