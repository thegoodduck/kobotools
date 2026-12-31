-- ktvideo: KOReader side of the native video engine (bin/ktvdec, source native/ktvdec/ktvdec.c).
--
--   local V = require("ktvideo")
--   if V.available() then
--       local h = V.start{ url = ..., audio = ..., pcm = fifo, start = 0, w = 536, h = 304, fmt = "bgrx", rot = 0 }
--       -- fmt: "bgrx" | "rgbx" (32-bit buffer), "y8" (grey), or grey already dithered by ktvdec for the
--       -- mono modes (8-bit buffer; send these with the panel's own dither off): "y8d" (2 levels, 0/255),
--       -- "y8d16" (16 levels), "y1" (2 levels packed in the shared memory, unpacked by take()); hyst = 0..255
--       -- (dither hysteresis, ktvdec's default 4). Also a prerendered KTVR file as url (see ktvdec --help).
--       -- in the app's poll loop:
--       local st = h:status()        -- { state = "opening|playing|paused|seeking|ended|error", pos, dur, err, ... }
--       local ok, why = h:fresh(now) -- a new picture? (a few memory reads: look before getting a buffer)
--       local pts
--       if ok then pts, why = h:take(bb, now) end -- copies it into bb (a w x h BlitBuffer); its pts or nil, why
--       if not pts then delay = h:waitDelay(now, why) end -- when to look again
--       h:pause() h:resume() h:seek(sec) h:volume(0..100)
--       h:stop()
--   end
--
-- ktvdec runs as a child process: commands go to its stdin, pictures and status come back through a
-- shared-memory file in /tmp (a seqlock'd header + one picture, always the newest). Nothing blocks
-- KOReader: status() and take() are a few memory reads, the process does the network and decoding.
local ffi = require("ffi")
local bit = require("bit")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local C = ffi.C
require("ffi/posix_h")
pcall(ffi.cdef, [[ int munmap(void *, size_t); ]])

local V = {}
local HDR = 128
local MAGIC = 0x4656544b
local STATES = { [0] = "opening", "playing", "paused", "seeking", "ended", "error" }
local FMT_Y1 = 5 -- shared-memory format number of "y1" (0 bgrx, 1 rgbx, 2 y8, 3 y8d, 4 y8d16, 5 y1)
-- bytes per pixel of the buffer take() fills, per fmt (y1 is unpacked into an 8-bit buffer)
V.BPP = { bgrx = 4, rgbx = 4, y8 = 1, y8d = 1, y8d16 = 1, y1 = 1 }

local plugin_dir = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or ".")
if plugin_dir:sub(1, 1) ~= "/" then plugin_dir = lfs.currentdir() .. "/" .. plugin_dir end
V.LOG = "/tmp/kt-video.log"

local function q(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

-- The plugin folder is on the FAT partition: run a copy from /tmp with the exec bit set.
-- KT_VIDEO_BIN: a PC build of ktvdec for the desktop harness.
local bin_ready
function V.binary()
    local env = os.getenv("KT_VIDEO_BIN")
    if env and env ~= "" then return lfs.attributes(env, "mode") == "file" and env or nil end
    local src = plugin_dir .. "/bin/ktvdec"
    local a = lfs.attributes(src)
    if not a or a.mode ~= "file" then return nil end
    local dst = "/tmp/kt-ktvdec"
    local key = a.size .. ":" .. a.modification
    if bin_ready ~= key or lfs.attributes(dst, "size") ~= a.size then
        os.execute(string.format("cp %s %s.new && chmod 755 %s.new && mv %s.new %s", q(src), dst, dst, dst, dst))
        bin_ready = key
    end
    return lfs.attributes(dst, "mode") == "file" and dst or nil
end
function V.available() return V.binary() ~= nil end

-- KOReader's own CA bundle (the one LuaSec uses), so ktvdec checks HTTPS certificates
function V.caFile()
    local p = lfs.currentdir() .. "/data/ca-bundle.crt"
    return lfs.attributes(p, "mode") == "file" and p or nil
end

local H = {}
H.__index = H
V.H = H -- (test.lua builds handles on a fake shared-memory file)
local n_started = 0

-- o: url (required), audio, pcm, start, w, h, fmt ("bgrx" | "rgbx" | "y8" | "y8d" | "y8d16" | "y1"), hyst, curve,
-- rot (0/90/270), ua, alat (s),
-- vol (0-100), maxh (tallest HLS rendition to pick), timeout (s)
function V.start(o)
    local bin = V.binary()
    if not bin then return nil, "video engine missing (kt_video.koplugin/bin/ktvdec)" end
    n_started = n_started + 1
    local base = string.format("/tmp/kt-video-%d-%d", C.getpid(), n_started)
    local shm, pidf = base .. ".shm", base .. ".pid"
    os.remove(shm)
    local args = { q(bin), "--shm", q(shm), "-w", tostring(math.floor(o.w)), "-h", tostring(math.floor(o.h)),
        "-f", o.fmt or "bgrx" }
    if o.hyst then args[#args + 1] = "--hyst " .. math.floor(o.hyst) end
    -- curve = { A, D }: grey v' = A v + D (v 0..1) before ktvdec dithers (a mode's CSS brightness / contrast)
    if o.curve then args[#args + 1] = string.format("--curve %.4f,%.4f", o.curve[1], o.curve[2]) end
    if o.rot and o.rot ~= 0 then args[#args + 1] = "--rot " .. math.floor(o.rot) end
    if o.start and o.start > 0 then args[#args + 1] = string.format("--start %.2f", o.start) end
    if o.audio and o.pcm then args[#args + 1] = "--audio " .. q(o.audio) .. " --pcm " .. q(o.pcm) end
    if o.alat then args[#args + 1] = string.format("--alat %.3f", o.alat) end
    if o.vol then args[#args + 1] = "--vol " .. math.floor(o.vol) end
    if o.maxh then args[#args + 1] = "--maxh " .. math.floor(o.maxh) end
    if o.fps then args[#args + 1] = string.format("--fps %.1f", o.fps) end
    if o.conv == "ktv" or o.conv == "sws" then args[#args + 1] = "--conv " .. o.conv end
    if o.ua then args[#args + 1] = "--ua " .. q(o.ua) end
    if o.timeout then args[#args + 1] = "--timeout " .. tostring(o.timeout) end
    local ca = V.caFile()
    if ca then args[#args + 1] = "--ca " .. q(ca) end
    args[#args + 1] = q(o.url)
    -- $$ is the shell's pid, which exec hands to ktvdec
    local cmd = string.format("echo $$ > %s; exec %s 2>>%s", pidf, table.concat(args, " "), V.LOG)
    local pipe = io.popen(cmd, "w")
    if not pipe then return nil, "can't start the video engine" end
    logger.info("ktvideo: start", (o.url or ""):sub(1, 60), o.w .. "x" .. o.h, o.fmt or "bgrx", "rot", o.rot or 0)
    return setmetatable({ pipe = pipe, shm = shm, pidf = pidf, w = math.floor(o.w), h = math.floor(o.h),
        bpp = V.BPP[o.fmt or "bgrx"] or 4, last = 0, t0 = os.time() }, H)
end

function H:pid()
    if not self._pid then
        local f = io.open(self.pidf, "r")
        if f then self._pid = tonumber(f:read("*l") or ""); f:close() end
    end
    return self._pid
end
function H:alive()
    local pid = self:pid()
    if not pid or C.kill(pid, 0) ~= 0 then return false end
    -- an exited child stays a zombie until io.popen's pipe is closed: that counts as gone
    local f = io.open("/proc/" .. pid .. "/stat", "r")
    if not f then return false end
    local st = f:read("*l") or ""
    f:close()
    return st:match("^%d+ %b() (%a)") ~= "Z"
end

-- map the shared-memory file once ktvdec has written its header
function H:map()
    if self.m then return true end
    local fd = C.open(self.shm, 0) -- O_RDONLY
    if fd < 0 then return false end
    local size = HDR + 4096
    local m = C.mmap(nil, size, 1, 1, fd, 0) -- PROT_READ, MAP_SHARED
    if ffi.cast("intptr_t", m) == -1 then C.close(fd) return false end
    local u = ffi.cast("const uint32_t*", m)
    local ok = u[0] == MAGIC and u[1] == 2
    local stride, h, fmt = u[4], u[3], u[5]
    C.munmap(m, size)
    if not ok then C.close(fd) return false end
    self.size = HDR + stride * h
    m = C.mmap(nil, self.size, 1, 1, fd, 0)
    C.close(fd)
    if ffi.cast("intptr_t", m) == -1 then return false end
    self.m = ffi.cast("uint8_t*", m)
    self:attach(self.m, stride, fmt)
    return true
end

-- y1 -> 8-bit: each packed byte (MSB = leftmost pixel, 1 = white) becomes 8 bytes of 0 / 255, written as
-- two 32-bit words (unaligned 64-bit stores fault on 32-bit ARM)
local lut1
local function unpack1(dst, src, w)
    if not lut1 then
        lut1 = ffi.new("uint32_t[512]")
        local b8 = ffi.new("uint8_t[8]")
        for b = 0, 255 do
            for i = 0, 7 do b8[i] = bit.band(b, bit.rshift(128, i)) ~= 0 and 255 or 0 end
            local w32 = ffi.cast("uint32_t*", b8)
            lut1[2 * b], lut1[2 * b + 1] = w32[0], w32[1]
        end
    end
    local full = math.floor(w / 8)
    local d32 = ffi.cast("uint32_t*", dst)
    for i = 0, full - 1 do
        local b = src[i]
        d32[2 * i], d32[2 * i + 1] = lut1[2 * b], lut1[2 * b + 1]
    end
    for x = full * 8, w - 1 do
        dst[x] = bit.band(src[bit.rshift(x, 3)], bit.rshift(128, bit.band(x, 7))) ~= 0 and 255 or 0
    end
end

-- the pointers take() / fresh() read, made once per mapping (no cdata garbage per frame)
function H:attach(m, stride, fmt)
    self.m = m
    self.fmt = fmt or 0
    self.u = ffi.cast("const volatile uint32_t*", m)
    self.seqp = self.u + 6 -- offset 24
    self.ptsp = ffi.cast("const volatile int64_t*", m + 32)
    self.clockp = self.ptsp + 3 -- offset 56
    self.pix = m + HDR
    self.stride = stride
end

local function i64(p) return tonumber(ffi.cast("const int64_t*", p)[0]) end

function H:status()
    if not self:map() then
        local dead = self:pid() and not self:alive()
        return { state = dead and "error" or "opening", err = dead and "the video engine stopped" or nil, pos = 0, dur = 0 }
    end
    local u, m = self.u, self.m
    local st = {
        state = STATES[u[11]] or "opening",
        pos = i64(m + 56) / 1e6, dur = i64(m + 48) / 1e6, pts = i64(m + 32) / 1e6,
        eof = u[10] ~= 0, dropped = u[7], shown = u[18], src_w = u[16], src_h = u[17], audio = u[19] ~= 0,
    }
    if st.state == "error" then st.err = ffi.string(m + 80):gsub("%z.*", "") end
    if st.state ~= "error" and st.state ~= "ended" and self:pid() and not self:alive() then
        st.state, st.err = "error", "the video engine stopped"
    end
    return st
end

-- Is there a picture take() hasn't returned yet? true, or false and why not: "same" (none since the
-- last take) or "busy" (ktvdec is writing one right now). A few memory reads: callers look before they
-- get a buffer, so polling for the next picture costs nothing per look. now (seconds, any clock the
-- caller also gives waitDelay) notes when a new picture was first seen.
function H:fresh(now)
    if not self:map() then return false, "busy" end
    local s = self.seqp[0]
    if s == self.last then return false, "same" end
    if s % 2 == 1 then return false, "busy" end
    if s ~= self.seen_seq then self.seen_seq, self.t_seen = s, now end
    return true
end

-- copy the newest picture into bb (same size; 32-bit for bgrx/rgbx, 8-bit for y8). Returns its pts
-- (seconds) when there was a new one, else nil and why not ("same" / "busy", as fresh()).
-- Seqlock: seq is odd while ktvdec writes; a copy counts only if seq was even and unchanged across it.
function H:take(bb, now)
    if not self:map() then return nil, "busy" end
    local seq = self.seqp
    local dst = ffi.cast("uint8_t*", bb.data)
    local dstride = tonumber(bb.stride)
    local sstride = self.stride
    local rows = math.min(self.h, bb:getHeight())
    for _ = 1, 3 do
        local s1 = seq[0]
        if s1 == self.last then return nil, "same" end
        -- being written: the write takes milliseconds (a whole sws_scale), so spinning here can't win;
        -- the caller looks again in a moment (waitDelay)
        if s1 % 2 == 1 then return nil, "busy" end
        local src = self.pix
        if self.fmt == FMT_Y1 then
            local w = math.min(self.w, dstride)
            for y = 0, rows - 1 do unpack1(dst + y * dstride, src + y * sstride, w) end
        elseif dstride == sstride then
            ffi.copy(dst, src, sstride * rows)
        else
            local rowb = math.min(self.w * self.bpp, dstride, sstride)
            for y = 0, rows - 1 do ffi.copy(dst + y * dstride, src + y * sstride, rowb) end
        end
        if seq[0] == s1 then
            self.last = s1
            if s1 ~= self.seen_seq then self.seen_seq, self.t_seen = s1, now end
            local pts = tonumber(self.ptsp[0])
            -- media seconds between ktvdec's pictures (it converts at most --fps a second): how soon the
            -- next one is due
            local shown = self.u[18]
            local ps, pp = self.p_shown, self.p_pts
            if ps and shown > ps then
                local d = (pts - pp) / 1e6 / (shown - ps)
                if d > 0.004 and d < 1 then self.period = self.period and (self.period * 0.7 + d * 0.3) or d end
            end
            self.p_shown, self.p_pts = shown, pts
            return pts / 1e6
        end
        -- torn: ktvdec started the next picture during the copy; try again (it may be done already)
    end
    return nil, "busy"
end

-- The caller wants a picture now but fresh() / take() said not yet (why = "same" / "busy"): seconds to
-- wait before looking again. "busy": the write ends in a few ms. "same": ktvdec's next picture is due
-- one period after the current one, which is no later than either (when it was first seen + period)
-- or (its pts + period - ktvdec's clock, a clock that only lags): wake ~2 ms before the earlier of the
-- two, and never sleep more than 8 ms, so a wrong guess costs at most that. Not playing (opening,
-- paused, seeking, ended): nothing is due, 20 ms (the player's normal poll). (The player used to look
-- every millisecond: ~1000 wake-ups a second while paused, opening, or when ktvdec is slower than the
-- panel, CPU the decoder needs.)
function H:waitDelay(now, why)
    local u = self.u
    if not u then return 0.02 end
    if u[11] ~= 1 then return 0.02 end -- opening / paused / seeking / ended / error
    if why == "busy" then return 0.002 end
    local p = self.period or (1 / 15)
    local d = 0.01
    if self.t_seen and now then d = math.min(d, self.t_seen + p - now) end
    if self.p_pts then d = math.min(d, (self.p_pts + p * 1e6 - tonumber(self.clockp[0])) / 1e6) end
    return math.max(0.002, math.min(0.008, d - 0.002))
end

function H:cmd(s)
    if not self.pipe or not self:alive() then return false end -- never write into a dead pipe (SIGPIPE)
    local ok = pcall(function() self.pipe:write(s, "\n"); self.pipe:flush() end)
    return ok
end
function H:pause() return self:cmd("p") end
function H:resume() return self:cmd("r") end
function H:seek(t) return self:cmd(string.format("s %.3f", math.max(0, t or 0))) end
function H:volume(v) return self:cmd("v " .. math.floor(math.max(0, math.min(100, v or 100)))) end

function H:stop()
    if self.stopped then return end
    self.stopped = true
    self:cmd("q")
    local pid = self:pid()
    if pid and pid > 1 then C.kill(pid, 15) end
    if self.pipe then pcall(self.pipe.close, self.pipe); self.pipe = nil end
    if self.m then C.munmap(ffi.cast("void*", self.m), self.size); self.m = nil end
    os.remove(self.shm)
    os.remove(self.pidf)
end

return V
