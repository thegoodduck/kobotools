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

-- /proc/<pid>/stat -> name, ticks (utime + stime), rss pages, state letter, threads, start (ticks after
-- boot); the name may hold spaces and parentheses
function M.parsePidStat(text)
    if type(text) ~= "string" then return nil end
    local name = text:match("^%s*%d+ %((.*)%) ")
    local rest = text:match(".*%) (.*)$")
    if not name or not rest then return nil end
    local f = {}
    for w in rest:gmatch("%S+") do f[#f + 1] = w end
    -- rest starts at field 3 (state): utime = field 14 -> f[12], stime = f[13], threads = field 20 -> f[18],
    -- starttime = field 22 -> f[20], rss = field 24 -> f[22]
    local ut, stt, rss = tonumber(f[12]), tonumber(f[13]), tonumber(f[22])
    if not ut or not stt then return nil end
    return name, ut + stt, math.max(0, rss or 0), f[1], tonumber(f[18]), tonumber(f[20])
end

-- /proc/<pid>/cmdline (arguments separated by NULs) -> one line; nil when empty (kernel threads)
function M.parseCmdline(text)
    if type(text) ~= "string" then return nil end
    local s = text:gsub("%z+$", ""):gsub("%z", " "):gsub("[%c]", " ")
    s = s:match("^%s*(.-)%s*$")
    return s ~= "" and s or nil
end

-- what a /proc state letter means
local STATES = { R = "running", S = "sleeping", D = "waiting for the disk", Z = "zombie (finished, not reaped)",
    T = "stopped", t = "stopped by a debugger", I = "idle", X = "dead", W = "paging", P = "parked" }
function M.stateName(c) return c and (STATES[c] or c) or "unknown" end

-- /proc/loadavg -> { 1-min, 5-min, 15-min, running = n, total = n } (nil when unreadable)
function M.parseLoadavg(text)
    local s = type(text) == "string" and text or ""
    local a, b, c = s:match("^%s*(%d+%.?%d*)%s+(%d+%.?%d*)%s+(%d+%.?%d*)")
    if not a then return nil end
    local r, t = s:match("^%s*%S+%s+%S+%s+%S+%s+(%d+)/(%d+)")
    return { tonumber(a), tonumber(b), tonumber(c), running = tonumber(r), total = tonumber(t) }
end

-- /proc/uptime -> seconds since boot, idle seconds (summed over the cores); nil when unreadable
function M.parseUptime(text)
    local u, i = (type(text) == "string" and text or ""):match("^%s*(%d+%.?%d*)%s*(%d*%.?%d*)")
    return tonumber(u), tonumber(i)
end

-- a sysfs cpufreq value in kHz -> MHz (nil when absent or nonsense)
function M.parseFreq(text)
    local k = tonumber((type(text) == "string" and text or ""):match("^%s*(%d+)%s*$"))
    if not k or k <= 0 then return nil end
    return math.floor(k / 1000 + 0.5)
end

-- `ip -4 -o addr show <iface>` (or `ifconfig`) output -> the first IPv4 address that isn't loopback
function M.parseIp(text)
    for a in (type(text) == "string" and text or ""):gmatch("inet a?d?d?r?:?(%d+%.%d+%.%d+%.%d+)") do
        if not a:match("^127%.") then return a end
    end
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

-- Battery change in % per hour from (time, percent) samples: the least-squares slope, so the 1 %
-- steps of the gauge don't make it jump; negative while draining. nil with under 5 minutes of samples.
function M.drainRate(samples)
    local n = type(samples) == "table" and #samples or 0
    if n < 2 then return nil end
    local t0 = samples[1].t
    if samples[n].t - t0 < 300 then return nil end
    local sx, sy, sxx, sxy = 0, 0, 0, 0
    for i = 1, n do
        local x, y = (samples[i].t - t0) / 3600, samples[i].p
        sx, sy, sxx, sxy = sx + x, sy + y, sxx + x * x, sxy + x * y
    end
    local d = n * sxx - sx * sx
    if d <= 0 then return nil end
    return (n * sxy - sx * sy) / d
end

-- Battery time estimate: minutes left (discharging) or to full (charging) at the drainRate of the
-- samples; nil when there isn't enough change yet.
function M.batteryEta(samples, charging)
    local rate = M.drainRate(samples)
    if not rate or rate == 0 then return nil end
    local last = samples[#samples].p
    if charging and rate > 0 then return (100 - last) / rate * 60 end
    if not charging and rate < 0 then return last / -rate * 60 end
end

-- The samples to estimate from: the newest run of the log ({t=, p=, c=charging}) in one charging
-- state, newer than now - window, cut where the log has a gap of over 30 minutes (the monitor was
-- closed: the Kobo may have been charged meanwhile) or the level moves against the state.
function M.batterySegment(log, now, window)
    local out = {}
    local n = type(log) == "table" and #log or 0
    if n == 0 then return out end
    local last = log[n]
    local c = last.c and true or false
    local i = n
    while i >= 1 do
        local s = log[i]
        if type(s) ~= "table" or not s.t or not s.p then break end
        if (s.c and true or false) ~= c then break end
        if now and window and now - s.t > window then break end
        local nx = out[1]
        if nx then
            if nx.t - s.t > 1800 then break end
            if (not c and s.p < nx.p) or (c and s.p > nx.p) then break end -- went up while draining (or down while charging)
        end
        table.insert(out, 1, s)
        i = i - 1
    end
    return out
end

-- A session series: values averaged over `step`-second buckets, the last `max` buckets kept.
-- s:add(v, t); s:values() -> list of averages, oldest first (the bucket in progress included).
function M.series(max, step)
    local s = { max = max or 360, step = step or 10, done = {}, bucket = nil, sum = 0, n = 0 }
    function s:add(v, t)
        if type(v) ~= "number" or v ~= v then return end
        local b = math.floor((t or 0) / self.step)
        if self.bucket ~= b then
            if self.n > 0 then
                self.done[#self.done + 1] = self.sum / self.n
                if #self.done > self.max - 1 then table.remove(self.done, 1) end
            end
            self.bucket, self.sum, self.n = b, 0, 0
        end
        self.sum, self.n = self.sum + v, self.n + 1
    end
    function s:values()
        local r = {}
        for i, v in ipairs(self.done) do r[i] = v end
        if self.n > 0 then r[#r + 1] = self.sum / self.n end
        return r
    end
    return s
end

-- min, average and max of a list of numbers (nil for an empty list)
function M.stats(list)
    local n = type(list) == "table" and #list or 0
    if n == 0 then return nil end
    local mn, mx, sum = math.huge, -math.huge, 0
    for i = 1, n do local v = list[i]; mn = math.min(mn, v); mx = math.max(mx, v); sum = sum + v end
    return mn, sum / n, mx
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

-- the files of a power_supply battery folder that parseBattery reads
M.BATTERY_FILES = { "capacity", "status", "health", "voltage_now", "current_now", "temp", "cycle_count",
    "charge_now", "charge_full", "charge_full_design" }

-- battery fields from the text of its sysfs files (files: name -> text, nil when the file is missing)
-- -> { pct=, status=, charging=, full=, health=, volts=, ma= (signed as the driver gives it), watts=, temp=,
--      cycles=, wear= (% of the design capacity left) }
function M.parseBattery(files)
    files = type(files) == "table" and files or {}
    local function n(k)
        local v = files[k]
        return type(v) == "string" and tonumber(v:match("^%s*(%-?%d+%.?%d*)%s*$")) or nil
    end
    local function s(k)
        local v = files[k]
        v = type(v) == "string" and v:match("^%s*([^\n]-)%s*\n?$") or nil
        return (v and v ~= "") and v or nil
    end
    local b = { pct = n("capacity"), status = s("status"), health = s("health") }
    local cn, cf, cd = n("charge_now"), n("charge_full"), n("charge_full_design")
    if not b.pct and cn and cf and cf > 0 then b.pct = math.floor(cn * 100 / cf + 0.5) end
    if b.pct then b.pct = math.max(0, math.min(100, b.pct)) end
    if cf and cd and cd > 0 then b.wear = math.floor(cf * 100 / cd + 0.5) end
    local uv, ua, t = n("voltage_now"), n("current_now"), n("temp")
    if uv and uv > 0 then b.volts = uv > 100000 and uv / 1e6 or uv / 1e3 end -- µV (or mV on some drivers)
    if ua then b.ma = math.abs(ua) > 20000 and ua / 1000 or ua end -- µA (or mA)
    if b.volts and b.ma then b.watts = b.volts * math.abs(b.ma) / 1000 end
    if t then b.temp = math.abs(t) >= 150 and t / 10 or t end -- tenths of a °C (or whole degrees)
    b.cycles = n("cycle_count")
    if b.cycles and b.cycles < 0 then b.cycles = nil end
    b.charging = b.status == "Charging"
    b.full = b.status == "Full"
    return b
end

function M.readBattery(dir)
    if not dir then return nil end
    local f = {}
    for _, k in ipairs(M.BATTERY_FILES) do f[k] = M.slurp(dir .. "/" .. k) end
    return M.parseBattery(f)
end

-- one thermal zone from its `type` and `temp` file texts -> { name=, c= } or nil
function M.parseThermalZone(typ, temp, fallback)
    local t = tonumber((type(temp) == "string" and temp or ""):match("^%s*(%-?%d+)%s*$"))
    if not t then return nil end
    local c = math.abs(t) >= 1000 and t / 1000 or t -- millidegrees (or whole degrees)
    if c < -40 or c > 150 then return nil end -- a sensor that isn't there
    local name = type(typ) == "string" and typ:match("^%s*(%S[^\n]-)%s*$") or nil
    return { name = name or fallback or "zone", c = c }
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
        local z = M.parseThermalZone(M.slurp(base .. "/" .. e .. "/type"), M.slurp(base .. "/" .. e .. "/temp"), e)
        if z then r[#r + 1] = z end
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
            local name, ticks, rss, state, threads = M.parsePidStat(M.slurp("/proc/" .. e .. "/stat"))
            if name then r[#r + 1] = { pid = tonumber(e), name = name, ticks = ticks, rss = rss, state = state, threads = threads } end
        end
    end
    return r
end

-- top processes by CPU share since the previous sample (prev: pid -> ticks), then by memory;
-- by = "mem" sorts by memory first. dtotal is the change of the "cpu" line's total (all cores), so
-- 100% means every core busy.
function M.topProcs(procs, prev, dtotal, n, by)
    for _, p in ipairs(procs) do
        local before = prev and prev[p.pid]
        p.cpu = (before and dtotal and dtotal > 0) and math.max(0, math.min(100, (p.ticks - before) * 100 / dtotal)) or 0
    end
    return M.sortProcs(procs, by, n)
end

-- sort processes (that have .cpu and .rss) in place by "cpu" (then memory) or "mem" (then CPU);
-- returns the first n
function M.sortProcs(procs, by, n)
    for _, p in ipairs(procs) do p.cpu = tonumber(p.cpu) or 0; p.rss = tonumber(p.rss) or 0 end
    table.sort(procs, function(a, b)
        if by == "mem" then
            if a.rss ~= b.rss then return a.rss > b.rss end
            if math.abs(a.cpu - b.cpu) > 0.05 then return a.cpu > b.cpu end
        else
            if math.abs(a.cpu - b.cpu) > 0.05 then return a.cpu > b.cpu end
            if a.rss ~= b.rss then return a.rss > b.rss end
        end
        return a.pid < b.pid
    end)
    local out = {}
    for i = 1, math.min(n or 10, #procs) do out[i] = procs[i] end
    return out
end

return M
