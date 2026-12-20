-- ktvideo: KOReader side of the native video engine (bin/ktvdec, source native/ktvdec/ktvdec.c).
--
--   local V = require("ktvideo")
--   if V.available() then
--       local h = V.start{ url = ..., audio = ..., pcm = fifo, start = 0, w = 536, h = 304, fmt = "bgrx", rot = 0 }
--       -- in the app's poll loop:
--       local st = h:status()        -- { state = "opening|playing|paused|seeking|ended|error", pos, dur, err, ... }
--       local pts = h:take(bb)       -- copies the newest picture into bb (a w x h BlitBuffer), nil if none new
--       h:pause() h:resume() h:seek(sec) h:volume(0..100)
--       h:stop()
--   end
--
-- ktvdec runs as a child process: commands go to its stdin, pictures and status come back through a
-- shared-memory file in /tmp (a seqlock'd header + one picture, always the newest). Nothing blocks
-- KOReader: status() and take() are a few memory reads, the process does the network and decoding.
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local C = ffi.C
require("ffi/posix_h")
pcall(ffi.cdef, [[ int munmap(void *, size_t); ]])

local V = {}
local HDR = 128
local MAGIC = 0x4656544b
local STATES = { [0] = "opening", "playing", "paused", "seeking", "ended", "error" }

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
local n_started = 0

-- o: url (required), audio, pcm, start, w, h, fmt ("bgrx" | "rgbx" | "y8"), rot (0/90/270), ua, alat (s),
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
    if o.rot and o.rot ~= 0 then args[#args + 1] = "--rot " .. math.floor(o.rot) end
    if o.start and o.start > 0 then args[#args + 1] = string.format("--start %.2f", o.start) end
    if o.audio and o.pcm then args[#args + 1] = "--audio " .. q(o.audio) .. " --pcm " .. q(o.pcm) end
    if o.alat then args[#args + 1] = string.format("--alat %.3f", o.alat) end
    if o.vol then args[#args + 1] = "--vol " .. math.floor(o.vol) end
    if o.maxh then args[#args + 1] = "--maxh " .. math.floor(o.maxh) end
    if o.fps then args[#args + 1] = string.format("--fps %.1f", o.fps) end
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
        bpp = (o.fmt == "y8") and 1 or 4, last = 0, t0 = os.time() }, H)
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
    local stride, h = u[4], u[3]
    C.munmap(m, size)
    if not ok then C.close(fd) return false end
    self.size = HDR + stride * h
    m = C.mmap(nil, self.size, 1, 1, fd, 0)
    C.close(fd)
    if ffi.cast("intptr_t", m) == -1 then return false end
    self.m = ffi.cast("uint8_t*", m)
    self.u = ffi.cast("const volatile uint32_t*", self.m)
    self.stride = stride
    return true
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

-- copy the newest picture into bb (same size; 32-bit for bgrx/rgbx, 8-bit for y8). Returns its pts
-- (seconds) when there was a new one, else nil.
function H:take(bb)
    if not self:map() then return nil end
    local seq = ffi.cast("const volatile uint32_t*", self.m + 24)
    local dst = ffi.cast("uint8_t*", bb.data)
    local dstride = tonumber(bb.stride)
    local rowb = math.min(self.w * self.bpp, dstride, self.stride)
    local rows = math.min(self.h, bb:getHeight())
    for _ = 1, 20 do
        local s1 = seq[0]
        if s1 == self.last then return nil end
        if s1 % 2 == 0 then
            local src = self.m + HDR
            if dstride == self.stride then
                ffi.copy(dst, src, self.stride * rows)
            else
                for y = 0, rows - 1 do ffi.copy(dst + y * dstride, src + y * self.stride, rowb) end
            end
            if seq[0] == s1 then
                self.last = s1
                return i64(self.m + 32) / 1e6
            end
        end
    end
    return nil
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
