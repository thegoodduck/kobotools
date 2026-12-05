-- (shared helper block, duplicated per app on purpose: each plugin is self-contained)
local Device = require("device")
local Screen = Device.screen
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local InfoMessage = require("ui/widget/infomessage")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")

local H = {}

local function kt()
    return package.loaded["kt_common"]
end

-- Persistent LuaSettings for this app (falls back to a temp dir if kt_common is missing).
function H.settings(app)
    local dir
    local K = kt()
    if K and K.dataDir then
        local ok, d = pcall(K.dataDir, app)
        if ok then dir = d end
    end
    dir = dir or ("/tmp/kobotools-" .. app)
    if not dir:find("^/mnt") then pcall(function() require("libs/libkoreader-lfs").mkdir(dir) end) end
    return require("luasettings"):open(dir .. "/settings.lua")
end

function H.info(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout or 4 })
end

-- Full-screen list. o = { title, items, on_close, left_icon, on_left, per_page, font_size }
-- Items: { text=, mandatory=, callback=, bold=, dim=, hold_callback= }
-- Only the root menu gets on_close (quits the app); sub-menus just close.
function H.menu(o)
    local m = (o.max_lines and require("ktkit").tallMenu() or Menu):new{
        title = o.title,
        item_table = o.items or {},
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        is_borderless = true,
        is_popout = false,
        is_enable_shortcut = false,
        items_per_page = o.per_page or 9,
        items_font_size = o.font_size,
        items_mandatory_font_size = o.mandatory_font_size,
        title_bar_left_icon = o.left_icon,
        close_callback = o.on_close,
        multilines_show_more_text = o.multiline,
        items_max_lines = o.max_lines,
        single_line = o.single_line,
    }
    m.onMenuSelect = function(_self, item)
        if item.callback then
            local ok, err = pcall(item.callback)
            if not ok then
                logger.err("kobotools menu callback:", err)
                H.info("Error: " .. tostring(err))
            end
        end
        return true
    end
    m.onMenuHold = function(_self, item)
        if item.hold_callback then pcall(item.hold_callback) end
        return true
    end
    if o.on_left then m.onLeftButtonTap = o.on_left end
    UIManager:show(m)
    return m
end

function H.close(w)
    if w then UIManager:close(w) end
end

-- Replace menu content in place.
function H.refill(m, title, items)
    m:switchItemTable(title, items)
end

function H.viewer(title, text, opts)
    opts = opts or {}
    local TextViewer = require("ui/widget/textviewer")
    local size = opts.font_size or 26
    local v = TextViewer:new{
        title = title,
        text = text,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        text_type = "general",
        text_types = { general = { monospace_font = opts.mono or false, font_size = size, justified = false } },
        buttons_table = opts.buttons,
        add_default_buttons = opts.buttons and true or nil,
        auto_para_direction = true,
    }
    UIManager:show(v)
    return v
end

function H.input(title, hint, cb, initial, numeric)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = title,
        input = initial or "",
        input_hint = hint,
        input_type = numeric and "number" or nil,
        buttons = {{
            { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "OK", is_enter_default = true, callback = function()
                local t = dlg:getInputText()
                UIManager:close(dlg)
                cb(t)
            end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function H.confirm(text, ok_cb, ok_text)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{ text = text, ok_text = ok_text or "OK", ok_callback = ok_cb })
end

-- Run fn(); when online. Shows "text" while working. done(a, b) gets fn's results.
function H.work(text, fn, done)
    local function go()
        local msg = InfoMessage:new{ text = text }
        UIManager:show(msg)
        UIManager:forceRePaint()
        local ok, a, b = pcall(fn)
        UIManager:close(msg)
        UIManager:forceRePaint()
        if not ok then
            logger.err("kobotools work:", a)
            H.info("Error: " .. tostring(a), 5)
            return
        end
        if done then
            local ok2, err = pcall(done, a, b)
            if not ok2 then
                logger.err("kobotools done:", err)
                H.info("Error: " .. tostring(err), 5)
            end
        end
    end
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.runWhenOnline then
        NetworkMgr:runWhenOnline(go)
    else
        go()
    end
end

-- Blocking HTTP GET. Returns body or nil, errmsg. Never throws.
function H.fetch(url, headers)
    local ok, body, err = pcall(function()
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local http = url:find("^https") and require("ssl.https") or require("socket.http")
        local sink = {}
        socketutil:set_timeout(12, 40)
        local r, code = http.request{
            url = url,
            method = "GET",
            headers = headers or { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" },
            sink = socketutil.table_sink(sink),
            redirect = true,
        }
        socketutil:reset_timeout()
        if r == nil then return nil, "network error: " .. tostring(code) end
        if code ~= 200 then return nil, "HTTP " .. tostring(code) end
        return table.concat(sink)
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(body)
    end
    return body, err
end

-- GET + JSON decode. Returns table or nil, errmsg.
function H.getJSON(url)
    local body, err = H.fetch(url)
    if not body then return nil, err end
    local ok, data = pcall(function() return require("json").decode(body) end)
    if not ok or type(data) ~= "table" then return nil, "bad response" end
    return data
end

function H.urlencode(s)
    return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", hellip = "...",
    mdash = "-", ndash = "-", lsquo = "'", rsquo = "'", ldquo = '"', rdquo = '"', copy = "(c)",
    laquo = "<<", raquo = ">>", bull = "*", middot = "-", euro = "EUR", trade = "TM", reg = "(R)" }

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64) end
    return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
        0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end

function H.decodeEntities(s)
    s = s:gsub("&#[xX](%x+);", function(h) local n = tonumber(h, 16); return n and utf8char(n) or "" end)
    s = s:gsub("&#(%d+);", function(d) local n = tonumber(d); return n and utf8char(n) or "" end)
    s = s:gsub("&(%a+);", function(name) return ENT[name] or ENT[name:lower()] or ("&" .. name .. ";") end)
    return s
end

-- Tolerant HTML -> plain text.
function H.html2text(s)
    if not s or s == "" then return "" end
    s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    s = s:gsub("<!%-%-.-%-%->", "")
    s = s:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
    s = s:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
    s = s:gsub("</[pP]>", "\n\n")
    s = s:gsub("<[pP][%s>/][^>]*>", "\n\n")
    s = s:gsub("<[pP]>", "\n\n")
    s = s:gsub("</[dD][iI][vV]>", "\n")
    s = s:gsub("</[hH]%d>", "\n\n")
    s = s:gsub("<[hH]%d[^>]*>", "\n\n")
    s = s:gsub("<[lL][iI][^>]*>", "\n * ")
    s = s:gsub("<[pP][rR][eE][^>]*>", "\n")
    s = s:gsub("</[pP][rR][eE]>", "\n")
    s = s:gsub("<[aA]%s[^>]-[hH][rR][eE][fF]%s*=%s*[\"']([^\"']*)[\"'][^>]*>(.-)</[aA]>", function(href, txt)
        local plain = txt:gsub("<[^>]*>", "")
        if plain == "" or plain == href or not href:find("^https?://") then return plain end
        return plain .. " [" .. href .. "]"
    end)
    s = s:gsub("<[^>]*>", "")
    s = H.decodeEntities(s)
    s = s:gsub("\r", "")
    s = s:gsub("[ \t]+\n", "\n")
    s = s:gsub("\n[ \t]+", "\n")
    s = s:gsub("\n\n\n+", "\n\n")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- Word-wrap (byte based, good enough) with a per-line prefix.
function H.wrap(text, width, prefix)
    prefix = prefix or ""
    local out = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            if #line + #word + 1 > width and line ~= "" then
                out[#out + 1] = prefix .. line
                line = word
            else
                line = (line == "") and word or (line .. " " .. word)
            end
        end
        out[#out + 1] = prefix .. line
    end
    return table.concat(out, "\n")
end

function H.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function H.register(name, fn)
    _G.KT_APPS = rawget(_G, "KT_APPS") or {}
    _G.KT_APPS[name] = fn
end
-- (end shared helper block)

local lfs = require("libs/libkoreader-lfs")

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function readLine(path)
    local s = readFile(path)
    if not s then return nil end
    return (s:gsub("%s+$", ""))
end

local function popen(cmd)
    local ok, res = pcall(function()
        local p = io.popen(cmd .. " 2>/dev/null")
        if not p then return nil end
        local s = p:read("*a")
        p:close()
        return s
    end)
    if ok and res and res ~= "" then return (res:gsub("%s+$", "")) end
    return nil
end

local function human(bytes)
    if not bytes then return "?" end
    local units = { "B", "KB", "MB", "GB", "TB" }
    local i = 1
    while bytes >= 1024 and i < #units do bytes = bytes / 1024; i = i + 1 end
    if i <= 2 then return string.format("%d %s", bytes, units[i]) end
    return string.format("%.1f %s", bytes, units[i])
end

local function dur(sec)
    sec = math.floor(sec)
    local d = math.floor(sec / 86400)
    local h = math.floor(sec % 86400 / 3600)
    local m = math.floor(sec % 3600 / 60)
    if d > 0 then return string.format("%dd %dh %dm", d, h, m) end
    if h > 0 then return string.format("%dh %dm", h, m) end
    return string.format("%dm %ds", m, sec % 60)
end

local function bar(pct, width)
    width = width or 20
    local filled = math.floor(pct / 100 * width + 0.5)
    return string.rep("#", filled) .. string.rep("-", width - filled)
end

local function battery()
    local base = "/sys/class/power_supply"
    local found
    if lfs.attributes(base, "mode") == "directory" then
        for name in lfs.dir(base) do
            if name ~= "." and name ~= ".." then
                local typ = readLine(base .. "/" .. name .. "/type")
                local cap = tonumber(readLine(base .. "/" .. name .. "/capacity") or "")
                if typ == "Battery" and cap and readLine(base .. "/" .. name .. "/scope") ~= "Device" then
                    found = { pct = cap, status = readLine(base .. "/" .. name .. "/status") or "Unknown", name = name,
                        health = readLine(base .. "/" .. name .. "/health"),
                        temp = tonumber(readLine(base .. "/" .. name .. "/temp") or "") }
                    break
                end
            end
        end
    end
    if not found then
        local ok, pd = pcall(function() return Device:getPowerDevice() end)
        local emu = false
        pcall(function() emu = Device:isEmulator() or Device:isDesktop() or not Device:hasBattery() end)
        if ok and pd and not emu then
            local ok2, cap = pcall(function() return pd:getCapacity() end)
            local ok3, chg = pcall(function() return pd:isCharging() end)
            if ok2 and type(cap) == "number" and cap >= 0 then
                found = { pct = cap, status = (ok3 and chg) and "Charging" or "Discharging", name = "device" }
            end
        end
    end
    return found
end

local function storage(path)
    local ok, du = pcall(function() return require("util").diskUsage(path) end)
    if ok and du and du.total and du.total > 0 then return du, path end
    return nil
end

local function memory()
    local s = readFile("/proc/meminfo")
    if not s then return nil end
    local function kb(key) return tonumber(s:match(key .. ":%s*(%d+)")) end
    local total, avail, free = kb("MemTotal"), kb("MemAvailable"), kb("MemFree")
    if not total then return nil end
    avail = avail or ((free or 0) + (kb("Cached") or 0) + (kb("Buffers") or 0))
    return { total = total * 1024, avail = avail * 1024, swap_total = (kb("SwapTotal") or 0) * 1024,
        swap_free = (kb("SwapFree") or 0) * 1024 }
end

local function localIP()
    local ok, ip, iface = pcall(function()
        local socket = require("socket")
        local udp = socket.udp()
        udp:settimeout(1)
        udp:setpeername("10.255.255.255", 80) -- no packet is sent; just selects a route
        local addr = udp:getsockname()
        udp:close()
        if addr and addr ~= "0.0.0.0" then return addr end
    end)
    if ok and ip then return ip end
    -- fallback: parse `ip` output
    local out = popen("ip -4 -o addr show scope global")
    if out then
        local ifc, addr = out:match("%d+:%s+(%S+)%s+inet%s+([%d%.]+)")
        if addr then return addr, ifc end
    end
    return nil
end

local function wifi()
    local state, ssid
    local NetworkMgr
    pcall(function() NetworkMgr = require("ui/network/manager") end)
    local has_toggle = false
    pcall(function() has_toggle = Device:hasWifiToggle() end)
    if NetworkMgr and has_toggle then
        local ok, on = pcall(function() return NetworkMgr:isWifiOn() end)
        if ok then state = on and "On" or "Off" end
    end
    -- Linux wireless interfaces
    local wl = readFile("/proc/net/wireless")
    local iface
    if wl then iface = wl:match("\n%s*(%w+):") end
    if iface then
        ssid = popen("iwgetid -r") or popen("iwgetid " .. iface .. " -r")
        state = state or "Up"
    end
    local ip = localIP()
    if not state then state = ip and "Connected (wired / unknown)" or "Not connected" end
    if state == "On" and not ip then state = "On, not connected" end
    if state == "On" and ip then state = "Connected" end
    return state, ssid, ip, iface
end

local function kernel()
    local r = readLine("/proc/sys/kernel/osrelease")
    local arch = popen("uname -m")
    if not r then r = popen("uname -r") end
    if r and arch then return r .. " (" .. arch .. ")" end
    return r
end

local function koreaderVersion()
    local ok, v = pcall(function() return require("version"):getCurrentRevision() end)
    if ok and v then return v end
    return "?"
end

local function deviceName()
    local ok, m = pcall(function() return Device.model end)
    if ok and m then return tostring(m) end
    return "Unknown"
end

local function collect()
    local rows = {}
    local function add(label, value, bold)
        rows[#rows + 1] = { text = label, mandatory = value, bold = bold }
    end

    local b = battery()
    if b then
        local chg = b.status
        if chg == "Charging" then chg = "charging"
        elseif chg == "Full" then chg = "full"
        elseif chg == "Discharging" or chg == "Not charging" then chg = "on battery"
        else chg = chg:lower() end
        add("Battery", string.format("%d%%  (%s)", b.pct, chg), true)
        add("   " .. bar(b.pct, 24), "")
    else
        add("Battery", "n/a (no battery)", true)
    end

    local path = "/mnt/onboard"
    local du = storage(path)
    if not du then path = "/"; du = storage(path) end
    if du then
        local pct = du.used and du.total and math.floor(du.used / du.total * 100 + 0.5) or 0
        add("Storage free (" .. path .. ")", human(du.available) .. " of " .. human(du.total), true)
        add("   " .. bar(pct, 24), string.format("%d%% used", pct))
    else
        add("Storage", "n/a", true)
    end

    local mem = memory()
    if mem then
        local used = mem.total - mem.avail
        local pct = math.floor(used / mem.total * 100 + 0.5)
        add("RAM used", human(used) .. " of " .. human(mem.total), true)
        add("   " .. bar(pct, 24), string.format("%d%%", pct))
        if mem.swap_total > 0 then
            add("Swap", human(mem.swap_total - mem.swap_free) .. " of " .. human(mem.swap_total))
        end
    else
        add("RAM", "n/a", true)
    end

    local up = tonumber((readLine("/proc/uptime") or ""):match("^([%d%.]+)"))
    add("Uptime", up and dur(up) or "n/a", true)
    local l1, l5, l15 = (readLine("/proc/loadavg") or ""):match("^([%d%.]+)%s+([%d%.]+)%s+([%d%.]+)")
    add("Load (1/5/15 min)", l1 and (l1 .. "  " .. l5 .. "  " .. l15) or "n/a", true)

    local state, ssid, ip, iface = wifi()
    add("Wi-Fi", state .. (ssid and (" - " .. ssid) or ""), true)
    add("IP address" .. (iface and (" (" .. iface .. ")") or ""), ip or "none", true)

    add("Device", deviceName(), true)
    add("KOReader", koreaderVersion(), true)
    add("Kernel", kernel() or "n/a", true)

    -- how long apps take to open from the launcher (recorded by kt_kit, last 20 launches)
    local okk, Kit = pcall(require, "ktkit")
    local log = okk and Kit.settings("startup"):readSetting("log")
    if type(log) == "table" and #log > 0 then
        local n, tot, ini, sh = 0, 0, 0, 0
        for i = 1, math.min(10, #log) do
            local r = log[i]
            if type(r) == "table" and r.total then n = n + 1; tot = tot + r.total; ini = ini + (r.init or 0); sh = sh + (r.shell or 0) end
        end
        if n > 0 then
            add("App opening time", string.format("%.1f s  (average of %d)", tot / n, n), true)
            add("   KOReader starting + loading apps", string.format("%.1f s", ini / n))
            add("   launcher to KOReader", string.format("%.1f s", sh / n))
            add("   last: " .. tostring(log[1].app), string.format("%.1f s", log[1].total or 0))
        end
    end
    return rows
end

H.register("sysinfo", function(on_close)
    local menu
    local function build()
        local ok, rows = pcall(collect)
        if not ok then
            logger.err("sysinfo collect:", rows)
            rows = { { text = "Error reading system info", mandatory = tostring(rows) } }
        end
        local items = {}
        items[#items + 1] = { text = "Refresh", bold = true, mandatory = os.date("%H:%M:%S"),
            callback = function()
                H.refill(menu, "System info", build())
                UIManager:setDirty(menu, "ui")
            end }
        for _i, r in ipairs(rows) do items[#items + 1] = r end
        items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
        return items
    end
    menu = H.menu{ title = "System info", items = build(), on_close = on_close, per_page = 16,
        font_size = 24, mandatory_font_size = 24 }
end)

return WidgetContainer:extend{ name = "kt_sysinfo", is_doc_only = false }
