-- kobotools: Link to PC. A background plugin (not a launcher app). While a Claude App is open and
-- Wi-Fi is already on, it asks the PC's cc-bridge (same address/token as the Claude Code app) for
-- queued requests and answers them. READ-ONLY by design: device info, list a folder, read a file,
-- screenshot. Paths are limited to the kobotools/KOReader folders and /tmp. Turn it off in Updates.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local ROOTS = { "/mnt/onboard/.adds/", "/mnt/onboard/.kobotools/", "/tmp/" }
local MAX_READ = 2 * 1024 * 1024

local function allowed(path, extra)
    if type(path) ~= "string" or path:find("%.%.") then return false end
    for _, r in ipairs(ROOTS) do if path:sub(1, #r) == r or path .. "/" == r then return true end end
    if extra and path:sub(1, #extra) == extra then return true end
    return false
end

local Link = WidgetContainer:extend{ name = "kt_link", is_doc_only = false }

function Link:init()
    if (os.getenv("KT_APP") or "") == "" then return end -- only inside Claude Apps sessions
    UIManager:scheduleIn(5, function() self:tick() end)
end

function Link:conf()
    local KT = package.loaded["kt_common"]
    if not KT then return nil end
    local LuaSettings = require("luasettings")
    if not self.st then self.st = LuaSettings:open(KT.dataDir("link") .. "/state.lua") end
    if self.st:readSetting("enabled") == false then return nil end
    local cc = LuaSettings:open(KT.dataDir("ccremote") .. "/settings.lua"):readSetting("bridge")
    if not cc or (cc.host or "") == "" or (cc.token or "") == "" then return nil end
    return cc
end

function Link:post(cc, path, body, t1, t2)
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socketutil = require("socketutil")
    local json = require("rapidjson")
    local data = json.encode(body)
    local sink = {}
    socketutil:set_timeout(t1 or 2, t2 or 4)
    local ok, r, code = pcall(http.request, {
        url = string.format("http://%s:%d%s", cc.host, tonumber(cc.port) or 8765, path), method = "POST",
        headers = { ["Authorization"] = "Bearer " .. cc.token, ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#data) },
        source = ltn12.source.string(data), sink = ltn12.sink.table(sink) })
    socketutil:reset_timeout()
    if not ok or r == nil or code ~= 200 then return nil end
    local okj, res = pcall(json.decode, table.concat(sink))
    return okj and res or nil
end

function Link:info()
    local Device = require("device")
    local i = { app = os.getenv("KT_APP"), model = Device.model, screen = Device.screen:getWidth() .. "x" .. Device.screen:getHeight() }
    pcall(function() i.battery = Device:getPowerDevice():getCapacity() end)
    pcall(function() i.charging = Device:getPowerDevice():isCharging() end)
    pcall(function() i.koreader = require("version"):getCurrentRevision() end)
    local f = io.open("/proc/meminfo")
    if f then
        local m = f:read("*a"); f:close()
        i.mem_free_mb = math.floor((tonumber(m:match("MemAvailable:%s*(%d+)")) or 0) / 1024)
        i.mem_total_mb = math.floor((tonumber(m:match("MemTotal:%s*(%d+)")) or 0) / 1024)
    end
    f = io.open("/proc/uptime")
    if f then i.uptime_min = math.floor((tonumber(f:read("*n")) or 0) / 60); f:close() end
    return i
end

function Link:run(job)
    local lfs = require("libs/libkoreader-lfs")
    local extra = require("datastorage"):getDataDir() .. "/" -- the KOReader dir (desktop testing)
    local a = job.args or {}
    if job.op == "info" then return self:info() end
    if job.op == "ls" then
        if not allowed(a.path, extra) then error("path not allowed") end
        local out = {}
        for name in lfs.dir(a.path) do
            if name ~= "." and name ~= ".." then
                local at = lfs.attributes(a.path .. "/" .. name) or {}
                out[#out + 1] = { name = name, mode = at.mode, size = at.size }
            end
        end
        table.sort(out, function(x, y) return x.name < y.name end)
        return out
    end
    if job.op == "read" then
        if not allowed(a.path, extra) then error("path not allowed") end
        local f = assert(io.open(a.path, "rb"))
        local size = f:seek("end")
        f:seek("set", math.max(0, size - MAX_READ))
        local data = f:read("*a"); f:close()
        local n = tonumber(a.tail) or 0
        if n > 0 then
            local lines = {}
            for l in (data .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
            data = table.concat(lines, "\n", math.max(1, #lines - n), #lines)
        end
        return data
    end
    if job.op == "shot" then
        local path = "/tmp/kt-link-shot.png"
        require("device").screen:shot(path)
        local f = assert(io.open(path, "rb"))
        local data = f:read("*a"); f:close()
        os.remove(path)
        return (require("mime").b64(data))
    end
    error("unknown op")
end

function Link:tick()
    local delay = 6
    local ok, err = pcall(function()
        local cc = self:conf()
        if not cc then delay = 60 return end
        local NetworkMgr = require("ui/network/manager")
        if not NetworkMgr:isConnected() then delay = 15 return end -- never switch Wi-Fi on ourselves
        local res = self:post(cc, "/api/link/poll", { wait = 0, info = self.sent_info and nil or self:info() })
        if not res then self.fails = (self.fails or 0) + 1; delay = math.min(60, 6 * self.fails) return end
        self.fails, self.sent_info = 0, true
        for _, job in ipairs(res.jobs or {}) do
            local okr, data = pcall(self.run, self, job)
            self:post(cc, "/api/link/result", { id = job.id, ok = okr, data = okr and data or nil, error = (not okr) and tostring(data) or nil }, 3, 30)
            self.active = os.time()
        end
        if self.active and os.time() - self.active < 90 then delay = 2 end -- snappy while being used
    end)
    if not ok then logger.warn("kt_link:", err) end
    UIManager:scheduleIn(delay, function() self:tick() end)
end

return Link
