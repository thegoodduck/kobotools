-- kt_youtube background networking: everything slow runs in forked worker processes so the UI never
-- blocks, and several downloads run in parallel (one TLS handshake per file is the bottleneck on the
-- Kobo's CPU, so 4 workers ≈ 4x faster thumbnails).
--   N.run(fn, cb)        run fn() in a child; its (JSON-able) return value comes back to cb(res, err)
--   N.want(list)         wanted files { {path=, urls={...}}, ... } in priority order (replaces the queue)
--   N.poll()             reap finished workers, start new ones; call from the app's poll loop
--   N.gunzip(s)          inflate gzip/zlib data (zlib via FFI)
--   N.setMode(m)         "idle" (no Chromium) | "browser" (Chromium running) | "playing" (video on screen)
-- Memory: a worker is a fork of KOReader, and parsing one YouTube page dirties 40-90 MB in it. With
-- Chromium playing a video the Kobo's 512 MB can't hold many of them, so workers are started one at a
-- time, only while /proc/meminfo has room (per mode), and they mark themselves as the OOM killer's first
-- victims (oom_score_adj 1000; Chromium runs at 500), so a squeeze costs a worker, never the video.
local ffi = require("ffi")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local rapidjson = require("rapidjson")

local N = { jobs = {}, dl = {}, pending = {}, inflight = {}, seq = 0, mode = "idle", last_spawn = 0 }
N.DIR = "/tmp/kt-youtube-jobs"
N.PER_DL = 3      -- files per download worker
-- per mode: parallel jobs (feeds, search pages), parallel download workers, MB of MemAvailable needed
-- to start one more worker, and seconds between two starts (so meminfo sees the previous one grow)
N.LIMITS = {
    idle    = { jobs = 4, dl = 4, free = 70,  gap = 0 },
    browser = { jobs = 2, dl = 2, free = 120, gap = 1.0 },
    playing = { jobs = 1, dl = 0, free = 150, gap = 2.0 },
}

local function ensureDir(d) if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end end
local function exists(p) return lfs.attributes(p, "mode") == "file" end
N.exists = exists

local function now() return ffiutil.getTimestamp() end

function N.memAvailableMB()
    local f = io.open(os.getenv("KT_MEMINFO") or "/proc/meminfo", "r")
    if not f then return nil end
    local avail, free, cached
    for line in f:lines() do
        local k, v = line:match("^(%w+):%s+(%d+)")
        if k == "MemAvailable" then avail = tonumber(v); break
        elseif k == "MemFree" then free = tonumber(v)
        elseif k == "Cached" then cached = tonumber(v) end
    end
    f:close()
    local kb = avail or ((free or 0) + (cached or 0))
    return kb and math.floor(kb / 1024) or nil
end

function N.setMode(m) if N.LIMITS[m] then N.mode = m end end

-- may one more worker of `kind` ("jobs" | "dl") start now?
local function canSpawn(kind)
    local L = N.LIMITS[N.mode] or N.LIMITS.idle
    local running = kind == "jobs" and #N.jobs or #N.dl
    if running >= L[kind] then return false end
    if L.gap > 0 and now() - N.last_spawn < L.gap then return false end
    local mem = N.memAvailableMB()
    if mem and mem < L.free then
        -- always let one worker through when nothing else runs and there's still a sane margin,
        -- so a search, feed refresh or thumbnail page can't stall forever while the browser is open
        if not (N.mode ~= "playing" and #N.jobs + #N.dl == 0 and mem >= L.free * 0.6) then
            return false
        end
    end
    return true
end
N.canSpawn = canSpawn

-- first thing in every worker: be the OOM killer's first choice (before Chromium and KOReader)
local function childSetup()
    pcall(function()
        local f = io.open("/proc/self/oom_score_adj", "w")
        if f then f:write("1000"); f:close() end
    end)
end

---------------------------------------------------------------------------------------------------
-- gzip (inflate) through the zlib that KOReader ships
---------------------------------------------------------------------------------------------------
local Z
local function zlib()
    if Z ~= nil then return Z end
    Z = false
    pcall(function()
        ffi.cdef[[
        typedef struct ktyt_z_stream {
            const unsigned char *next_in; unsigned avail_in; unsigned long total_in;
            unsigned char *next_out; unsigned avail_out; unsigned long total_out;
            const char *msg; void *state; void *zalloc; void *zfree; void *opaque;
            int data_type; unsigned long adler; unsigned long reserved;
        } ktyt_z_stream;
        int inflateInit2_(ktyt_z_stream *strm, int windowBits, const char *version, int stream_size);
        int inflate(ktyt_z_stream *strm, int flush);
        int inflateEnd(ktyt_z_stream *strm);
        const char *zlibVersion(void);
        ]]
        Z = ffi.loadlib("z", 1)
    end)
    return Z
end
function N.canGunzip() return zlib() and true or false end

function N.gunzip(data)
    local z = zlib()
    if not z then return nil, "no zlib" end
    local strm = ffi.new("ktyt_z_stream")
    if z.inflateInit2_(strm, 15 + 32, z.zlibVersion(), ffi.sizeof(strm)) ~= 0 then return nil, "inflateInit failed" end
    local CH = 262144
    local out = ffi.new("unsigned char[?]", CH)
    local inbuf = ffi.new("unsigned char[?]", #data)
    ffi.copy(inbuf, data, #data)
    strm.next_in, strm.avail_in = inbuf, #data
    local parts = {}
    local ret
    repeat
        strm.next_out, strm.avail_out = out, CH
        ret = z.inflate(strm, 0)
        if ret ~= 0 and ret ~= 1 then z.inflateEnd(strm); return nil, "inflate error " .. ret end
        parts[#parts + 1] = ffi.string(out, CH - strm.avail_out)
    until ret == 1 or (strm.avail_in == 0 and strm.avail_out ~= 0)
    z.inflateEnd(strm)
    return table.concat(parts)
end

---------------------------------------------------------------------------------------------------
-- generic jobs
---------------------------------------------------------------------------------------------------
local function writeAtomic(path, data)
    local f = io.open(path .. ".part", "wb")
    if not f then return false end
    f:write(data); f:close()
    return os.rename(path .. ".part", path)
end
N.writeAtomic = writeAtomic

local queued = {}
local function startJob(j)
    N.seq = N.seq + 1
    j.out = N.DIR .. "/job" .. N.seq .. ".json"
    local out, fn = j.out, j.fn
    N.last_spawn = now()
    local pid = ffiutil.runInSubProcess(function()
        childSetup()
        local ok, res = pcall(fn)
        local okenc, s = pcall(rapidjson.encode, { ok = ok, res = ok and res or tostring(res) })
        if not okenc then s = rapidjson.encode({ ok = false, res = "encode: " .. tostring(s) }) end
        writeAtomic(out, s)
    end)
    if not pid then
        -- fork failed: run it here (blocking) so the feature still works
        local ok, res = pcall(fn)
        pcall(j.cb, ok and res or nil, not ok and tostring(res) or nil)
        return
    end
    j.pid, j.t = pid, os.time()
    N.jobs[#N.jobs + 1] = j
end

-- fn runs in a forked child (it may use the network, parse big pages…); cb(res, err) runs in the UI process.
-- A job whose worker vanished (OOM-killed) is retried once.
function N.run(fn, cb, timeout)
    ensureDir(N.DIR)
    local j = { fn = fn, cb = cb or function() end, timeout = timeout or 60, retries = 1 }
    if canSpawn("jobs") then startJob(j) else queued[#queued + 1] = j end
end

local function finishJob(j)
    local res, err
    local f = io.open(j.out, "rb")
    if f then
        local s = f:read("*a"); f:close(); os.remove(j.out)
        local ok, d = pcall(rapidjson.decode, s)
        if ok and type(d) == "table" then
            if d.ok then res = d.res else err = d.res end
        else err = "bad job result" end
    else
        if (j.retries or 0) > 0 then
            -- no result file: the worker was killed (out of memory) -> try again later
            j.retries = j.retries - 1
            logger.warn("kt_youtube: background job vanished, retrying")
            table.insert(queued, 1, j)
            return
        end
        err = "the background job failed"
    end
    local ok, e = pcall(j.cb, res, err)
    if not ok then logger.err("kt_youtube job cb:", e) end
end

---------------------------------------------------------------------------------------------------
-- parallel file downloads (thumbnails)
---------------------------------------------------------------------------------------------------
-- list: { {path=, urls={...}}, ... } most important first. Files already present / in flight are skipped.
function N.want(list)
    local p = {}
    for _, w in ipairs(list) do
        if not N.inflight[w.path] and not exists(w.path) and not exists(w.path .. ".fail") then p[#p + 1] = w end
    end
    N.pending = p
    N.poll()
end

local function startDownload(batch)
    local http = require("ktyt_api").http
    N.last_spawn = now()
    local pid = ffiutil.runInSubProcess(function()
        childSetup()
        for _, w in ipairs(batch) do
            local done = false
            for _, u in ipairs(w.urls) do
                local body, code = http("GET", u, nil, nil, { 5, 12 })
                if body and code == 200 and #body > 1200 then writeAtomic(w.path, body); done = true; break end
            end
            if not done then writeAtomic(w.path .. ".fail", "") end
        end
    end)
    if not pid then return false end
    for _, w in ipairs(batch) do N.inflight[w.path] = true end
    N.dl[#N.dl + 1] = { pid = pid, batch = batch, t = os.time() }
    return true
end

function N.busy() return #N.jobs > 0 or #N.dl > 0 or #N.pending > 0 or #queued > 0 end

function N.poll()
    -- generic jobs
    for i = #N.jobs, 1, -1 do
        local j = N.jobs[i]
        if ffiutil.isSubProcessDone(j.pid) then
            table.remove(N.jobs, i); finishJob(j)
        elseif os.time() - j.t > j.timeout then
            ffiutil.terminateSubProcess(j.pid)
            if ffiutil.isSubProcessDone(j.pid) then table.remove(N.jobs, i); os.remove(j.out); pcall(j.cb, nil, "timed out") end
        end
    end
    while #queued > 0 and canSpawn("jobs") do startJob(table.remove(queued, 1)) end
    -- downloads
    for i = #N.dl, 1, -1 do
        local d = N.dl[i]
        local done = ffiutil.isSubProcessDone(d.pid)
        if not done and os.time() - d.t > 45 then ffiutil.terminateSubProcess(d.pid); done = ffiutil.isSubProcessDone(d.pid) end
        if done then
            for _, w in ipairs(d.batch) do N.inflight[w.path] = nil end
            table.remove(N.dl, i)
        end
    end
    while #N.pending > 0 and canSpawn("dl") do
        local batch = {}
        while #batch < N.PER_DL and #N.pending > 0 do
            local w = table.remove(N.pending, 1)
            if not N.inflight[w.path] and not exists(w.path) then batch[#batch + 1] = w end
        end
        if #batch == 0 then break end
        if not startDownload(batch) then N.pending = {}; break end
    end
    return N.busy()
end

-- kill the thumbnail downloads (frees memory fast; unfinished files are fetched again later)
function N.stopDownloads()
    for _, d in ipairs(N.dl) do ffiutil.terminateSubProcess(d.pid) end
    for _ = 1, 20 do
        local left = 0
        for _, d in ipairs(N.dl) do if not ffiutil.isSubProcessDone(d.pid) then left = left + 1 end end
        if left == 0 then break end
        ffiutil.usleep(20000)
    end
    N.dl, N.inflight = {}, {}
end

function N.stopAll()
    for _, j in ipairs(N.jobs) do ffiutil.terminateSubProcess(j.pid) end
    for _, d in ipairs(N.dl) do ffiutil.terminateSubProcess(d.pid) end
    for _ = 1, 20 do
        local left = 0
        for _, j in ipairs(N.jobs) do if not ffiutil.isSubProcessDone(j.pid) then left = left + 1 end end
        for _, d in ipairs(N.dl) do if not ffiutil.isSubProcessDone(d.pid) then left = left + 1 end end
        if left == 0 then break end
        ffiutil.usleep(20000)
    end
    N.jobs, N.dl, N.pending, N.inflight, queued = {}, {}, {}, {}, {}
end

return N
