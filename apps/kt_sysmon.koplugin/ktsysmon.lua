-- System Monitor: readers and parsers for /proc and /sys (no KOReader dependencies, so they can be
-- unit-tested with plain LuaJIT: luajit apps/kt_sysmon.koplugin/test.lua).
local M = {}

function M.slurp(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end
local function line1(path)
    local s = M.slurp(path)
    return s and s:match("^[^\n]*")
end
M.line1 = line1
local function num(path) return tonumber(line1(path) or "") end
M.num = num

-- /proc/stat -> { all = {busy=, total=}, cores = { {busy=, total=}, ... } }
function M.parseStat(text)
    local r = { cores = {} }
    for name, rest in (text or ""):gmatch("(cpu%d*)%s+([^\n]+)") do
        local v = {}
        for n in rest:gmatch("%d+") do v[#v + 1] = tonumber(n) end
        if #v >= 4 then
            local total = 0
            for i = 1, math.min(#v, 8) do total = total + v[i] end
            local s = { busy = total - v[4] - (v[5] or 0), total = total }
            if name == "cpu" then r.all = s else r.cores[#r.cores + 1] = s end
        end
    end
    return r
end

-- busy % between two samples (nil when unknown)
function M.pct(a, b)
    if not a or not b or b.total <= a.total then return nil end
    return math.max(0, math.min(100, (b.busy - a.busy) * 100 / (b.total - a.total)))
end

-- /proc/meminfo -> kB values
function M.parseMeminfo(text)
    local m = {}
    for k, v in (text or ""):gmatch("([%w_%(%)]+):%s+(%d+)") do m[k] = tonumber(v) end
    local r = { total = m.MemTotal or 0, free = m.MemFree or 0, buffers = m.Buffers or 0, cached = (m.Cached or 0) + (m.SReclaimable or 0),
        swap_total = m.SwapTotal or 0, swap_free = m.SwapFree or 0 }
    r.avail = m.MemAvailable or (r.free + r.buffers + r.cached)
    r.used = math.max(0, r.total - r.avail)
    return r
end

-- /proc/net/dev -> { iface = { rx = bytes, tx = bytes } }
function M.parseNetdev(text)
    local r = {}
    for iface, rest in (text or ""):gmatch("%s*([%w%.%-_]+):%s*([^\n]+)") do
        local v = {}
        for n in rest:gmatch("%d+") do v[#v + 1] = tonumber(n) end
        if #v >= 9 then r[iface] = { rx = v[1], tx = v[9] } end
    end
    return r
end

-- `df -k` output -> { {fs=, size=, used=, avail=, mount=} } in kB (busybox and GNU, wrapped lines too)
function M.parseDf(text)
    local r, pending = {}, nil
    for line in (text or ""):gmatch("[^\n]+") do
        if not line:match("^Filesystem") then
            local f = {}
            for w in line:gmatch("%S+") do f[#f + 1] = w end
            if #f == 1 then pending = f[1]
            else
                if pending then table.insert(f, 1, pending); pending = nil end
                if #f >= 6 and tonumber(f[2]) then
                    r[#r + 1] = { fs = f[1], size = tonumber(f[2]), used = tonumber(f[3]), avail = tonumber(f[4]), mount = f[6] }
                end
            end
        end
    end
    return r
end

-- `du -sk a b c` output -> { {kb=, path=, name=} }, biggest first
function M.parseDu(text)
    local r = {}
    for line in (text or ""):gmatch("[^\n]+") do
        local kb, path = line:match("^(%d+)%s+(.+)$")
        if kb then
            path = path:gsub("/+$", "")
            r[#r + 1] = { kb = tonumber(kb), path = path, name = path:match("([^/]+)$") or path }
        end
    end
    table.sort(r, function(a, b) if a.kb ~= b.kb then return a.kb > b.kb end return a.path < b.path end)
    return r
end

-- the shell command that measures the folders under root (top level, hidden ones too)
function M.duCommand(root)
    local q = "'" .. tostring(root):gsub("'", "'\\''") .. "'"
    return "cd " .. q .. " 2>/dev/null && du -sk -- * .[!.]* 2>/dev/null"
end

-- /proc/<pid>/stat -> name, ticks (utime + stime), rss pages; the name may hold spaces and parentheses
function M.parsePidStat(text)
    if not text then return nil end
    local name = text:match("^%d+ %((.*)%) ")
    local rest = text:match(".*%) (.*)$")
    if not name or not rest then return nil end
    local f = {}
    for w in rest:gmatch("%S+") do f[#f + 1] = w end
    -- rest starts at field 3 (state): utime = field 14 -> f[12], stime = f[13], rss = field 24 -> f[22]
    local ut, stt, rss = tonumber(f[12]), tonumber(f[13]), tonumber(f[22])
    if not ut or not stt then return nil end
    return name, ut + stt, rss or 0
end

-- /proc/net/wireless -> link quality 0..100 for iface (nil when absent)
function M.parseWireless(text, iface)
    for name, q in (text or ""):gmatch("%s*([%w]+):%s+%x+%s+([%d%.]+)") do
        if name == (iface or "wlan0") then return math.min(100, math.floor(tonumber(q) * 100 / 70 + 0.5)) end
    end
end

function M.fmtBytes(n)
    if not n then return "–" end
    local u = { "B", "KB", "MB", "GB", "TB" }
    local i = 1
    while n >= 1024 and i < #u do n = n / 1024; i = i + 1 end
    if i == 1 then return string.format("%d B", n) end
    return string.format(n >= 100 and "%.0f %s" or n >= 10 and "%.1f %s" or "%.2f %s", n, u[i])
end

function M.fmtDuration(s)
    s = math.floor(s or 0)
    local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
    if d > 0 then return string.format("%dd %dh", d, h) end
    if h > 0 then return string.format("%dh %02dm", h, m) end
    return string.format("%dm", m)
end

-- fixed-size history of numbers
function M.history(max)
    local h = { max = max or 120 }
    function h:push(v)
        self[#self + 1] = v
        if #self > self.max then table.remove(self, 1) end
    end
    return h
end

-- Battery time estimate from (time, percent) samples: minutes left (discharging) or to full
-- (charging), using the slope over the samples; nil when there isn't enough change yet.
function M.batteryEta(samples, charging)
    local n = #samples
    if n < 2 then return nil end
    local a, b = samples[1], samples[n]
    local dt, dp = b.t - a.t, b.p - a.p
    if dt < 300 or dp == 0 then return nil end -- at least 5 minutes and some change
    local rate = dp / dt -- % per second
    if charging and rate > 0 then return (100 - b.p) / rate / 60 end
    if not charging and rate < 0 then return b.p / -rate / 60 end
end

-- first battery under /sys/class/power_supply
function M.batteryDir(lfs)
    local base = "/sys/class/power_supply"
    local ok, iter, st = pcall(lfs.dir, base)
    if not ok then return nil end
    for e in iter, st do
        if e ~= "." and e ~= ".." and line1(base .. "/" .. e .. "/type") == "Battery" then return base .. "/" .. e end
    end
end

function M.readBattery(dir)
    if not dir then return nil end
    local b = { pct = num(dir .. "/capacity"), status = line1(dir .. "/status"), health = line1(dir .. "/health") }
    local uv, ua, t = num(dir .. "/voltage_now"), num(dir .. "/current_now"), num(dir .. "/temp")
    b.volts = uv and (uv > 100000 and uv / 1e6 or uv / 1e3) -- µV (or mV on some drivers)
    b.ma = ua and (math.abs(ua) > 20000 and ua / 1000 or ua) -- µA (or mA)
    b.temp = t and t / 10
    b.cycles = num(dir .. "/cycle_count")
    b.charging = b.status == "Charging"
    return b
end

-- thermal zones: { {name=, c=} }
function M.readThermal(lfs)
    local r = {}
    local base = "/sys/class/thermal"
    local ok, iter, st = pcall(lfs.dir, base)
    if not ok then return r end
    local names = {}
    for e in iter, st do if e:match("^thermal_zone%d+$") then names[#names + 1] = e end end
    table.sort(names, function(a, b) return tonumber(a:match("%d+")) < tonumber(b:match("%d+")) end)
    for _, e in ipairs(names) do
        local t = num(base .. "/" .. e .. "/temp")
        if t then r[#r + 1] = { name = line1(base .. "/" .. e .. "/type") or e, c = t > 1000 and t / 1000 or t } end
    end
    return r
end

-- processes: list of { pid=, name=, ticks=, rss= (pages) }
function M.readProcs(lfs)
    local r = {}
    local ok, iter, st = pcall(lfs.dir, "/proc")
    if not ok then return r end
    for e in iter, st do
        if e:match("^%d+$") then
            local name, ticks, rss = M.parsePidStat(M.slurp("/proc/" .. e .. "/stat"))
            if name then r[#r + 1] = { pid = tonumber(e), name = name, ticks = ticks, rss = rss } end
        end
    end
    return r
end

-- top processes by CPU share since the previous sample (prev: pid -> ticks), then by memory
function M.topProcs(procs, prev, dtotal, n)
    for _, p in ipairs(procs) do
        local before = prev and prev[p.pid]
        p.cpu = (before and dtotal and dtotal > 0) and math.max(0, (p.ticks - before) * 100 / dtotal) or 0
    end
    table.sort(procs, function(a, b)
        if math.abs(a.cpu - b.cpu) > 0.05 then return a.cpu > b.cpu end
        return a.rss > b.rss
    end)
    local out = {}
    for i = 1, math.min(n or 10, #procs) do out[i] = procs[i] end
    return out
end

return M
