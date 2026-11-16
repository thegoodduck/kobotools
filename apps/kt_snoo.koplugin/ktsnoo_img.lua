-- kt_snoo images: thumbnails and post pictures are downloaded by forked worker processes (the UI
-- never waits on the network), saved under /tmp, then decoded + scaled in the UI process on demand
-- and kept in a small in-memory cache.
--   I.want(urls)          download these (priority order; replaces the previous wish list)
--   I.get(url, w, h, how) BlitBuffer | nil (not downloaded yet) | false (failed). how = "cover"|"fit"
--   I.on_ready            called (at most once a second) when new files have arrived
local Blitbuffer = require("ffi/blitbuffer")
local RenderImage = require("ui/renderimage")
local UIManager = require("ui/uimanager")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local I = { dir = "/tmp/kt-snoo-img", mem = {}, order = {}, queue = {}, workers = {}, inflight = {} }
local MAX_WORKERS, PER_WORKER, MEM_KEEP = 3, 4, 40
local MAX_BYTES = 8 * 1024 * 1024

local function exists(p) return lfs.attributes(p, "mode") == "file" end
local function hash(s)
    local h1, h2 = 5381, 52711
    for i = 1, #s do
        local c = s:byte(i)
        h1 = (h1 * 33 + c) % 4294967296
        h2 = (h2 * 31 + c) % 4294967296
    end
    return string.format("%08x%08x", h1, h2)
end
function I.path(url) return I.dir .. "/" .. hash(url) end

function I.init(http)
    I.http = http
    if lfs.attributes(I.dir, "mode") ~= "directory" then lfs.mkdir(I.dir) end
    -- keep /tmp small: drop files from earlier sessions
    for f in lfs.dir(I.dir) do
        if f ~= "." and f ~= ".." then os.remove(I.dir .. "/" .. f) end
    end
end

function I.state(url)
    local p = I.path(url)
    if exists(p) then return "ready" end
    if exists(p .. ".fail") then return "failed" end
    if I.inflight[url] then return "loading" end
    return "missing"
end

local function poll() I.poll() end

local function spawn(batch)
    local http = I.http
    local pid = ffiutil.runInSubProcess(function()
        for _, url in ipairs(batch) do
            local path = I.path(url)
            local ok = false
            local body, code = http("GET", url, { Accept = "image/*" }, nil, MAX_BYTES)
            if body and code == 200 and #body > 200 then
                local f = io.open(path .. ".part", "wb")
                if f then
                    f:write(body); f:close()
                    os.rename(path .. ".part", path)
                    ok = true
                end
            end
            if not ok then
                local f = io.open(path .. ".fail", "wb")
                if f then f:write(tostring(code)); f:close() end
            end
        end
    end)
    if not pid then
        logger.warn("kt_snoo: could not fork image worker")
        for _, url in ipairs(batch) do I.inflight[url] = nil end
        return false
    end
    I.workers[#I.workers + 1] = { pid = pid, batch = batch }
    return true
end

function I.pump()
    while #I.workers < MAX_WORKERS and #I.queue > 0 do
        local batch = {}
        while #batch < PER_WORKER and #I.queue > 0 do
            local url = table.remove(I.queue, 1)
            if I.state(url) == "missing" then
                batch[#batch + 1] = url
                I.inflight[url] = true
            end
        end
        if #batch == 0 then break end
        if not spawn(batch) then break end
    end
    if #I.workers > 0 and not I.scheduled then
        I.scheduled = true
        UIManager:scheduleIn(1, poll)
    end
end

-- /tmp is RAM on the Kobo: keep at most MAX_FILES pictures, dropping the oldest
local MAX_FILES = 250
local function prune()
    local files = {}
    for f in lfs.dir(I.dir) do
        if f ~= "." and f ~= ".." then
            local p = I.dir .. "/" .. f
            files[#files + 1] = { p, lfs.attributes(p, "modification") or 0 }
        end
    end
    if #files <= MAX_FILES then return end
    table.sort(files, function(a, b) return a[2] < b[2] end)
    for k = 1, #files - MAX_FILES + 40 do os.remove(files[k][1]) end
end

function I.want(urls)
    I.wants = (I.wants or 0) + 1
    if I.wants % 10 == 0 then pcall(prune) end
    local q, seen = {}, {}
    for _, u in ipairs(urls) do
        if u and u ~= "" and not seen[u] and I.state(u) == "missing" then
            seen[u] = true
            q[#q + 1] = u
        end
    end
    I.queue = q
    I.pump()
end

function I.poll()
    I.scheduled = false
    local arrived = false
    for i = #I.workers, 1, -1 do
        local w = I.workers[i]
        if ffiutil.isSubProcessDone(w.pid) then
            table.remove(I.workers, i)
            for _, url in ipairs(w.batch) do I.inflight[url] = nil end
            arrived = true
        end
    end
    I.pump()
    if arrived and I.on_ready then
        local ok, err = pcall(I.on_ready)
        if not ok then logger.warn("kt_snoo on_ready:", err) end
    end
    if #I.workers > 0 and not I.scheduled then
        I.scheduled = true
        UIManager:scheduleIn(1, poll)
    end
end

function I.busy() return #I.workers > 0 or #I.queue > 0 end

local function remember(key, val)
    I.mem[key] = val
    I.order[#I.order + 1] = key
    while #I.order > MEM_KEEP do
        local old = table.remove(I.order, 1)
        local bb = I.mem[old]
        if bb then pcall(function() bb:free() end) end
        I.mem[old] = nil
    end
end

-- decode + scale. "cover": fill w x h exactly (centre crop). "fit": fit inside w x h.
function I.get(url, w, h, how)
    if not url then return false end
    w, h = math.floor(w), math.floor(h)
    local key = url .. "|" .. w .. "x" .. h .. "|" .. (how or "fit")
    local m = I.mem[key]
    if m ~= nil then return m end
    local st = I.state(url)
    if st == "failed" then return false end
    if st ~= "ready" then return nil end
    local ok, res = pcall(function()
        local f = io.open(I.path(url), "rb")
        if not f then return false end
        local data = f:read("*a")
        f:close()
        local bb = RenderImage:renderImageData(data, #data, false)
        if not bb then return false end
        local iw, ih = bb:getWidth(), bb:getHeight()
        if iw < 2 or ih < 2 then bb:free() return false end
        if how == "cover" then
            local sc = math.max(w / iw, h / ih)
            local sw, sh = math.max(w, math.floor(iw * sc + 0.5)), math.max(h, math.floor(ih * sc + 0.5))
            local scaled = RenderImage:scaleBlitBuffer(bb, sw, sh, true)
            local out = Blitbuffer.new(w, h, scaled:getType())
            out:blitFrom(scaled, 0, 0, math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
            scaled:free()
            return out
        end
        local sc = math.min(w / iw, h / ih)
        if sc > 2 then sc = 2 end -- don't blow tiny images up into mush
        return RenderImage:scaleBlitBuffer(bb, math.max(1, math.floor(iw * sc)), math.max(1, math.floor(ih * sc)), true)
    end)
    if not ok then
        logger.warn("kt_snoo image decode:", res)
        res = false
    end
    if res == false then os.rename(I.path(url), I.path(url) .. ".fail") end
    remember(key, res or false)
    return res or false
end

function I.freeMem()
    for _, bb in pairs(I.mem) do if bb then pcall(function() bb:free() end) end end
    I.mem, I.order = {}, {}
end

function I.stop()
    I.queue = {}
    for _, w in ipairs(I.workers) do pcall(ffiutil.terminateSubProcess, w.pid) end
    for _, w in ipairs(I.workers) do pcall(ffiutil.isSubProcessDone, w.pid) end
    I.workers, I.inflight = {}, {}
    UIManager:unschedule(poll)
    I.scheduled = false
    I.freeMem()
    I.on_ready = nil
end

return I
