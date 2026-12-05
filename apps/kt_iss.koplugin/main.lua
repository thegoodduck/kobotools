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

-- Blocking HTTP GET (follows redirects). Returns body or nil, errmsg. Never throws.
function H.fetch(url, headers)
    local ok, body, err = pcall(function()
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local hdrs = headers or { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" }
        for _hop = 1, 6 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(12, 40)
            local r, code, rh = http.request{
                url = url,
                method = "GET",
                headers = hdrs,
                sink = socketutil.table_sink(sink),
            }
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(code) end
            if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and rh and rh.location then
                local loc = rh.location
                if loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc end
                url = loc
            else
                if code ~= 200 then return nil, "HTTP " .. tostring(code) end
                return table.concat(sink)
            end
        end
        return nil, "too many redirects"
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
-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = {}
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

-- font sizes in real pixels (KOReader scales font sizes by DPI)
function K.fs(px)
    return px / (Screen:scaleBySize(100) / 100)
end

-- cached centered text drawing
local tcache = {}
function K.text(text, px, white, bold)
    local key = text .. "|" .. px .. "|" .. (white and 1 or 0) .. "|" .. (bold and 1 or 0)
    local tw = tcache[key]
    if not tw then
        tw = TextWidget:new{
            text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold,
            fgcolor = white and WHITE or BLACK,
        }
        tcache[key] = tw
    end
    return tw
end

function K.drawText(bb, text, px, x, y, w, h, white, bold)
    local tw = K.text(text, px, white, bold)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
end

-- thick line made from stamped squares
function K.line(bb, x1, y1, x2, y2, t, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local half = math.floor(t / 2)
    for i = 0, n, 2 do
        bb:paintRect(math.floor(x1 + dx * i / n) - half, math.floor(y1 + dy * i / n) - half, t, t, color)
    end
end

-- persistent settings (nil-safe)
function K.settings(app)
    local ok, res = pcall(function()
        local KT = package.loaded["kt_common"]
        local LuaSettings = require("luasettings")
        return LuaSettings:open(KT.dataDir(app) .. "/state.lua")
    end)
    if ok then return res end
    return nil
end

-- board widget: paint(self, bb, x, y); on_tap(self, x, y); on_hold(self, x, y)
function K.board(w, h, paint, on_tap, on_hold)
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.ges_events = {
        TapBoard = { GestureRange:new{ ges = "tap", range = function() return b.dimen end } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = function() return b.dimen end } },
    }
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        paint(self, bb, x, y)
    end
    function b:onTapBoard(_, ges)
        if on_tap then on_tap(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    function b:onHoldBoard(_, ges)
        if on_hold then on_hold(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    return b
end

-- status line
function K.status(w, h, px)
    local tw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px)), bold = true, max_width = w - 40 }
    local cc = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, tw }
    return {
        widget = cc,
        set = function(text) tw:setText(text) end,
    }
end

-- row of equally wide buttons. specs: { {text=, callback=, [invert=bool]}, ... }
function K.row(specs, total_w, h, gap, px)
    local n = #specs
    local bw = math.floor((total_w - gap * (n - 1)) / n)
    local hg = HorizontalGroup:new{}
    local btns = {}
    for i, sp in ipairs(specs) do
        local btn = Button:new{
            text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
            bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(6),
            text_font_size = K.fs(px or 32), text_font_bold = true,
            background = Blitbuffer.ColorRGB32(238, 224, 255, 0xFF),
            callback = sp.callback,
        }
        if sp.invert then btn.frame.invert = true end
        btns[i] = btn
        hg[#hg + 1] = btn
        if i < n then hg[#hg + 1] = HorizontalSpan:new{ width = gap } end
    end
    hg.buttons = btns
    return hg
end

function K.setBtn(btn, text, invert)
    btn:setText(text, btn.width)
    btn.frame.invert = invert and true or false
end

-- Build the full-screen app. o = { title, status, board, rows = {rowgroups}, on_close,
--   on_swipe = function(direction) }
-- layout constants are exposed via K.layout(nrows)
function K.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(100 * u)
    L.status = math.floor(84 * u)
    L.btn = math.floor(112 * u)
    L.gap = math.floor(16 * u)
    L.side = math.floor(36 * u)
    L.bottom = math.floor(24 * u)
    local avail = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    L.board = math.min(W - 2 * L.side, avail)
    return L
end

function K.root(L, o)
    local vg = VerticalGroup:new{ align = "center" }
    -- coloured title band (Kaleido colour screen)
    vg[#vg + 1] = FrameContainer:new{
        background = Blitbuffer.ColorRGB32(128, 48, 192, 0xFF), bordersize = 0, padding = 0, margin = 0,
        width = L.W, height = L.header,
        CenterContainer:new{
            dimen = Geom:new{ w = L.W, h = L.header },
            TextWidget:new{ text = o.title, face = Font:getFace("cfont", K.fs(62)), bold = true, fgcolor = Blitbuffer.COLOR_WHITE },
        },
    }
    vg[#vg + 1] = o.status.widget
    vg[#vg + 1] = o.board
    vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    for _, r in ipairs(o.rows) do
        vg[#vg + 1] = r
        vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    end
    local root = InputContainer:new{
        name = "kt_game", kt_header = L.header,
        covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = L.W, h = L.H },
        FrameContainer:new{
            background = WHITE, bordersize = 0, padding = 0, margin = 0,
            width = L.W, height = L.H,
            vg,
        },
    }
    root.key_events = { KTExit = { { "Back" } } }
    function root:onKTExit() self:exit() return true end
    function root:exit()
        UIManager:close(self)
        if o.on_close then o.on_close() end
    end
    if o.on_swipe then
        root.ges_events = {
            KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } },
        }
        function root:onKTSwipe(_, ges)
            o.on_swipe(ges.direction)
            return true
        end
    end
    local count = 0
    -- refresh the whole app; every 12th call (or force_full) does a flashing full refresh
    function root:refresh(force_full)
        count = count + 1
        if force_full or count % 12 == 0 then
            UIManager:setDirty(self, "full")
        else
            UIManager:setDirty(self, "ui")
        end
    end
    return root
end
-- ===== end kit =====

-- ===== ISS tracker =====
local API = "https://api.wheretheiss.at/v1/satellites/25544"
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local LAND, GRID = Blitbuffer.COLOR_LIGHT_GRAY, Blitbuffer.COLOR_GRAY_E

-- Coarse hand-simplified world outline: flat {lon, lat, lon, lat, ...} polygons.
local LANDS = {
    -- North America
    { -168,66, -162,70, -156,71.3, -141,69.6, -128,70, -115,68, -95,68, -90,69, -82,69, -86,66, -94,60,
      -93,58, -85,55, -82,52, -79,52, -78,58, -77,62, -72,61, -65,60, -62,57, -56,52, -60,50, -66,50,
      -71,47, -65,48, -64,46, -61,46, -66,44, -70,43, -70,41.7, -74,40.5, -76,38, -76,35, -81,31, -80,27,
      -80.5,25.2, -82,26.5, -83,29.5, -86,30.3, -89,30.2, -90,29, -94,29.5, -97,27.5, -97.5,22, -96,19,
      -94,18.2, -91,18.7, -90.5,21, -87,21.5, -88,16, -84,15.8, -83.3,11, -79.5,9.5, -77.5,8.5, -79.5,7.2,
      -82,8, -85.5,10, -87.5,13, -92,14.5, -96,15.8, -101,17.3, -105.5,20, -105.5,23, -109,26, -112.5,29.5,
      -114.7,31.7, -112.5,28.5, -110,24, -110,23, -112,24.5, -115,28, -117,32.5, -120.5,34.5, -122.5,37.5,
      -124,40.4, -124,46, -124.7,48.4, -123,49, -127,51, -130,54.5, -134,58, -140,59.8, -146,61, -152,59.5,
      -157,57, -162,55, -165,54.5, -160,58.5, -165,61, -162,64, -168,65.5 },
    -- Greenland
    { -73,78, -60,82, -30,83.5, -20,81, -18,77, -22,70, -32,68, -40,65, -43,60, -49,61, -53,66, -56,72, -68,76 },
    -- Baffin, Victoria, Ellesmere, Newfoundland
    { -80,73, -68,70.5, -62,67, -65,63, -72,64, -78,65, -74,68, -88,70, -90,73 },
    { -118,72.5, -105,73, -101,70, -110,68.5, -118,69.5 },
    { -90,76, -75,79, -62,82, -80,83, -92,81, -80,77 },
    { -59,47.6, -56,51.5, -53,49, -52.7,47.5, -55,46.8 },
    -- Cuba, Hispaniola
    { -85,22, -82,23.2, -77,21.8, -74.2,20.2, -77.5,19.9, -80,21.8, -84,21.8 },
    { -74.4,19.8, -72,19.9, -68.5,18.6, -71.5,17.6, -74.4,18.3 },
    -- South America
    { -77.5,8.5, -75,11, -72,12, -68,10.7, -62,10.7, -60,8.5, -57,6, -52,5, -50,1.5, -50,0, -44,-2.5,
      -39,-3.5, -35,-5.5, -35,-9, -39,-13, -39,-17.5, -41,-22, -45,-23.5, -48,-26, -49,-29, -53,-34, -57,-35,
      -57,-38, -62,-39, -65,-41, -64,-43, -67,-46, -66,-48, -69,-51.5, -68.5,-54, -65,-55, -72,-54, -75,-51,
      -74,-46, -73.5,-41, -73.7,-37, -71.5,-32, -71.5,-28, -70.3,-18, -76,-14, -79,-8, -81,-5, -80,-2,
      -80.5,0, -78.5,2, -77.4,4, -77.3,6.5 },
    -- Africa
    { -5.9,35.8, -2,35.1, 3,36.8, 10,37.2, 11,35, 10.2,33.5, 15,32.3, 20,32, 20,30.5, 25,31.7, 32,31.2,
      32.5,29.9, 35,24, 37.3,18.5, 39.5,15.5, 43,12.7, 44,10.5, 51,11.8, 51,10.4, 48,4.5, 41,-1.8, 39,-5,
      40.5,-10.5, 40.5,-15, 35,-20, 35.5,-24, 32.8,-26, 32.5,-28.8, 30,-31.5, 27,-33.5, 22,-34.2, 18.5,-34.2,
      17.8,-31, 15,-27, 14.5,-22.5, 12,-17, 13.5,-12, 12.2,-6, 9,-1, 9.7,3.5, 8.5,4.5, 5,5.8, 2,6.3, -2,4.8,
      -7.5,4.4, -12,7.5, -15,11, -17,14.7, -16.5,19.5, -17,21, -14.5,26, -10,29.5, -9.8,31, -8.5,33.5, -6,35.5 },
    -- Madagascar
    { 49.3,-12, 50.5,-15.5, 47.5,-24.5, 44,-25, 43.5,-21, 44.5,-16, 47,-15 },
    -- Eurasia
    { -5.9,36, -9,37, -8.8,40, -9.5,43, -2,43.5, -1.5,46, -4.5,48.3, -1.5,48.7, 1.5,50.2, 4,51.5, 5,53,
      8.5,54, 8.5,57, 10.5,57.7, 10.3,55, 12,54.2, 14,54, 19,54.4, 21,56, 21.5,57.5, 24,57.2, 24.2,59.4,
      30,59.9, 28,60.5, 23,60, 21.5,61, 21.3,63, 25,65, 22,65.8, 17.5,62.5, 17,60.5, 19,59.8, 16.5,57,
      14.5,56, 12.8,55.5, 11,59, 8,58, 5,59, 5,62, 10,64, 14,67.5, 18,69.7, 25,71, 31,70, 33,69.4, 41,67,
      40,64.5, 44,66.2, 44,68.5, 53,68.5, 60,69, 68,69, 68,72.5, 73,72.5, 80,73.5, 87,75, 100,77, 105,77.7,
      113,74, 127,73, 140,72.8, 150,71.5, 160,70, 170,70, 180,68.8, 180,65, 178,64.5, 172,64, 177,62.5,
      170,60, 164,59.8, 162,57, 163,54.5, 156,51, 155.5,57, 160,61, 155,59.5, 143,59.2, 137,54, 141,53,
      140,48, 135,43.5, 132,43, 130,42.5, 129.5,40.5, 128,38.5, 129.5,35.2, 126.5,34.5, 126.5,37.5, 125,39.5,
      121.5,39, 121,40.5, 118,39, 119,37.2, 122.5,37.2, 120.5,36, 119,34.5, 121.8,31.7, 122,30, 121,28,
      119.5,25.5, 117,23.5, 114,22.3, 110.5,21, 108,21.5, 106.5,19.5, 108.5,15.5, 109.3,12, 107,10.5, 105,8.7,
      105,10.5, 102.5,12, 100.5,13.5, 99.5,10, 100.5,7, 102,6, 103.5,4, 104,1.4, 103,1.5, 101.5,2.8, 100.5,4.5,
      100.2,6.5, 98.3,8, 98.5,12, 97.7,16.5, 94.5,16.2, 94,18.5, 92,21, 91,22.5, 89,22, 87,21.5, 85,19.8, 82,17,
      80.2,15.5, 80.3,13, 79.8,10.3, 77.5,8.1, 76.2,10, 74.8,12.8, 73,17.5, 72.8,21, 70.5,20.8, 68.8,22.5,
      70,24, 67,24.8, 62,25.2, 57.5,25.7, 56.5,27, 54,26.7, 51,28, 48.5,30, 48,29.5, 49.5,27, 50.2,26, 51.5,24.5,
      54,24.2, 56,26, 56.4,24.5, 59.8,22.5, 57.5,19, 55,17, 52,16, 48,14, 45,12.8, 43.2,13, 42.7,16, 40,20,
      38.5,24, 35,28, 34.9,29.5, 35,32, 35.8,34.5, 36,36, 32,36.2, 28,36.7, 26.5,38.5, 26.3,40, 24,40.7,
      22.7,40.3, 23,38, 22,36.5, 21,38.3, 19.5,40.5, 19.5,42, 16,43.5, 14,45, 13.5,45.7, 12.3,45.3, 13.5,43.5,
      14,42.2, 16,41.8, 18.5,40.2, 17,39, 16.5,38.5, 15.7,38, 16,39.5, 15.7,40, 14,41, 12.5,41.5, 10.5,43,
      8.5,44.3, 7,43.7, 6,43.1, 3.2,43.3, 3,42, 0.7,40.7, -0.3,39, 0.2,38.7, -1,37.5, -2.2,36.7, -5.4,36.1 },
    -- Great Britain, Ireland, Iceland, Svalbard, Novaya Zemlya, Sicily/Sardinia
    { -5.7,50, -3,50.6, 1.4,51.2, 1.7,52.7, 0,53.5, -1.5,55.5, -2,56.5, -3,57.6, -4,57.7, -3,58.6, -5,58.6,
      -6,57.5, -5.5,56, -5,55, -3,54.8, -3,53.5, -4.5,53.3, -4.2,52.3, -5.2,51.7, -3,51.4, -4.5,51 },
    { -10,51.7, -6,52.2, -6,54, -5.5,54.5, -7.5,55.2, -10,54, -9.5,53 },
    { -24,65.5, -22,66.4, -16,66.5, -14,65, -18,63.5, -22,63.8 },
    { 11,78.5, 16,80, 25,80.2, 20,77, 15,77 },
    { 52,71, 56,74, 68,77, 60,75, 55,72 },
    { 12.5,38, 15.5,38.2, 15,36.7 },
    { 8.5,41, 9.7,41, 9.5,39, 8.5,39 },
    -- Japan, Sakhalin, Taiwan, Hainan, Sri Lanka
    { 130.9,34, 133,35.5, 136,36, 137,37.3, 139,38, 140,40.5, 141.5,41.4, 142,39.5, 141,37, 140.8,35.7,
      139.8,35, 138,34.7, 136.8,34.5, 135.5,33.5, 135,34.6, 132.5,34.3 },
    { 140,41.5, 141,45.4, 145.5,43.3, 143,42 },
    { 130,33.5, 131.8,33.2, 131.2,31.2, 130.2,31.2, 129.8,33 },
    { 142,54, 143.5,53, 143,49, 142,46, 142,50 },
    { 121.5,25, 122,24.5, 120.8,22, 120.1,23.5 },
    { 108.7,19.5, 110.5,20, 111,19.5, 109.5,18.2 },
    { 79.8,9.8, 81.8,7.5, 81,6, 80,6.5, 79.8,8.5 },
    -- Sumatra, Java, Borneo, Sulawesi, New Guinea, Luzon, Mindanao
    { 95.3,5.5, 98,4, 100.5,2, 103.5,-1, 106,-3, 105.8,-5.8, 104.5,-5.8, 101,-2.5, 98.5,1, 96,3 },
    { 105.2,-6.8, 108,-6.5, 111,-6.5, 114.5,-7.7, 114,-8.7, 110,-8, 106,-7.2 },
    { 109,1.5, 111,1.8, 113,3.2, 115.5,5, 117,7, 119,5, 117.5,4, 118.5,1, 117,-1, 116,-3.5, 114.5,-4,
      111.5,-3.2, 110,-2.5, 109.5,0 },
    { 119.5,0, 121,1.4, 125,1.5, 123,0.5, 121.5,-1, 123,-1, 123,-4, 121.5,-4.7, 121,-2.8, 120.5,-5.5,
      119.5,-5.5, 119,-3 },
    { 131,-0.8, 134,-0.8, 135,-3.3, 138,-1.7, 141,-2.6, 145.8,-5.3, 147.5,-6, 147.5,-8, 150.5,-10.5,
      147,-10, 144,-7.8, 141,-9.1, 138,-8.3, 137.8,-5.5, 133,-4, 132,-2.8 },
    { 120.5,18.5, 122.2,18.4, 122,16.5, 121.6,14.2, 124,12.7, 123,13.8, 120.7,14.3, 120,16 },
    { 122,7, 123.5,8.5, 126.5,9, 126.3,6.8, 125.5,5.8, 124,6.5 },
    -- Australia, Tasmania, New Zealand
    { 113.5,-22, 114.2,-26, 115,-30, 115,-34.3, 118,-35, 123.5,-34, 126,-32.3, 131,-31.5, 134,-32.8,
      135.5,-34.8, 137.5,-35.5, 140,-38, 143.5,-38.8, 146.3,-39, 148,-37.8, 150,-37, 151.3,-33.8, 153.2,-30,
      153.5,-27, 152.5,-24, 150.5,-22.3, 148.7,-20.3, 146.2,-19, 145.3,-15, 143.5,-14, 142.5,-10.8,
      141.5,-13.5, 141.5,-17, 139.5,-17.5, 137,-15.5, 135.5,-14.8, 136.8,-12.2, 132.5,-11.4, 130,-13,
      129.5,-15, 127,-14, 124,-16.3, 122.2,-17.5, 121,-19.5, 117.5,-20.8, 114.5,-21.7 },
    { 145,-40.8, 148.3,-41, 147.8,-43.2, 146.2,-43.5 },
    { 172.7,-34.5, 175.5,-37, 178.5,-37.7, 177,-39.5, 175,-41.5, 174.8,-39.5, 173.8,-39.2, 174.7,-37 },
    { 172.7,-40.5, 174,-41.5, 173,-43.5, 171,-44.5, 170.5,-46, 168,-46.5, 166.5,-45.8, 168.5,-44, 171,-42.5 },
    -- Antarctica
    { -180,-78, -160,-78, -140,-75, -120,-74, -100,-72.5, -80,-73, -72,-70, -64,-65, -58,-64, -62,-70,
      -60,-75, -45,-78, -30,-78, -15,-72, 0,-70, 20,-69, 40,-68, 60,-67, 70,-69.5, 80,-67, 100,-66, 120,-66.5,
      140,-66.5, 150,-70, 165,-71, 170,-77, 180,-78, 180,-90, -180,-90 },
}
-- Inland seas (painted white on top of the land).
local SEAS = {
    { 28,41.9, 28.7,43.5, 29.7,45.2, 30.5,46.5, 32.5,45.4, 33.7,44.4, 35.5,45.3, 38,46.5, 37.5,44.7,
      41.5,43, 41.5,41.5, 36,41.5, 31,41.2, 29,41.1 },
    { 47,45, 49,46.5, 53,46.8, 53.5,45, 51,44.5, 51,42, 53,40, 53.8,37.5, 51,36.7, 49,38, 49,40,
      50.3,40.4, 49.5,42, 47.5,43 },
}

local MAPW = 1032
local MAPH = 516

local function px(lon) return math.floor((lon + 180) / 360 * (MAPW - 1) + 0.5) end
local function py(lat) return math.floor((90 - lat) / 180 * (MAPH - 1) + 0.5) end

-- Scanline polygon fill (even-odd), poly = flat lon/lat list.
local function fillPoly(bb, ox, oy, poly, color)
    local n = #poly / 2
    local X, Y = {}, {}
    local ymin, ymax = math.huge, -math.huge
    for i = 1, n do
        X[i], Y[i] = px(poly[2 * i - 1]), py(poly[2 * i])
        if Y[i] < ymin then ymin = Y[i] end
        if Y[i] > ymax then ymax = Y[i] end
    end
    for y = ymin, ymax do
        local xs = {}
        local j = n
        for i = 1, n do
            local y1, y2 = Y[j], Y[i]
            if (y1 <= y and y2 > y) or (y2 <= y and y1 > y) then
                xs[#xs + 1] = X[j] + (y - y1) * (X[i] - X[j]) / (y2 - y1)
            end
            j = i
        end
        table.sort(xs)
        for k = 1, #xs - 1, 2 do
            local a, b = math.floor(xs[k] + 0.5), math.floor(xs[k + 1] + 0.5)
            if b >= a then if Blitbuffer.isColor8(color) then bb:paintRect(ox + a, oy + y, b - a + 1, 1, color) else bb:paintRectRGB32(ox + a, oy + y, b - a + 1, 1, color) end end
        end
    end
end

local function strokePoly(bb, ox, oy, poly, color, closed)
    local n = #poly / 2
    local last = closed and n + 1 or n
    for i = 2, last do
        local a = (i - 1)
        local b = (i > n) and 1 or i
        K.line(bb, ox + px(poly[2 * a - 1]), oy + py(poly[2 * a]), ox + px(poly[2 * b - 1]), oy + py(poly[2 * b]), 2, color)
    end
end

-- Pre-render the static world map once into a bitmap (fast repaints on e-ink).
local mapbb
local function worldBitmap()
    if mapbb then return mapbb end
    local bb = Blitbuffer.new(MAPW, MAPH, Screen.bb and Screen.bb:getType() or nil)
    local KK = package.loaded["ktkit"]
    local SEA = KK and KK.C.lblue or WHITE
    local LANDC = KK and KK.rgb(0x9C, 0xD0, 0x80) or LAND
    if KK and bb:getType() ~= Blitbuffer.TYPE_BBRGB32 then
        bb:free(); bb = Blitbuffer.new(MAPW, MAPH, Blitbuffer.TYPE_BBRGB32)
    end
    if KK then KK.fill(bb, 0, 0, MAPW, MAPH, SEA) else bb:fill(WHITE) end
    -- graticule every 30 degrees
    for lon = -180, 180, 30 do bb:paintRect(px(lon), 0, 1, MAPH, GRID) end
    for lat = -90, 90, 30 do bb:paintRect(0, math.min(py(lat), MAPH - 1), MAPW, 1, GRID) end
    bb:paintRect(0, py(0), MAPW, 2, Blitbuffer.COLOR_GRAY_B) -- equator
    for _i, p in ipairs(LANDS) do fillPoly(bb, 0, 0, p, LANDC) end
    for _i, p in ipairs(SEAS) do fillPoly(bb, 0, 0, p, SEA) end
    for i, p in ipairs(LANDS) do strokePoly(bb, 0, 0, p, Blitbuffer.COLOR_GRAY_5, i < #LANDS) end
    for _i, p in ipairs(SEAS) do strokePoly(bb, 0, 0, p, Blitbuffer.COLOR_GRAY_5, true) end
    mapbb = bb
    return bb
end

local function fmtNum(v, dec)
    local s = string.format("%." .. (dec or 0) .. "f", v)
    local int, frac = s:match("^(-?%d+)(.*)$")
    int = int:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""):gsub("^%-,", "-")
    return int .. frac
end

local function fmtCoord(lat, lon)
    return string.format("%.2f %s   %.2f %s", math.abs(lat), lat >= 0 and "N" or "S",
        math.abs(lon), lon >= 0 and "E" or "W")
end

local VIS = {
    daylight = "daylight (sunlit)",
    visible = "visible (sunlit)",
    eclipsed = "eclipsed (shadow)",
}

-- Fetch current position + ~90 min of ground track (5 min steps). Returns table or nil, err.
local function fetchAll()
    local cur, err = H.getJSON(API)
    if not cur then return nil, err end
    if type(cur.latitude) ~= "number" or type(cur.longitude) ~= "number" then return nil, "bad response" end
    local now = tonumber(cur.timestamp) or os.time()
    local track = { { lat = cur.latitude, lon = cur.longitude, t = now } }
    local function chunk(from, to)
        local ts = {}
        for k = from, to do ts[#ts + 1] = tostring(now - 300 * k) end
        local data = H.getJSON(API .. "/positions?units=kilometers&timestamps=" .. table.concat(ts, ","))
        if type(data) == "table" then
            for _i, p in ipairs(data) do
                if type(p) == "table" and type(p.latitude) == "number" and type(p.longitude) == "number" then
                    track[#track + 1] = { lat = p.latitude, lon = p.longitude, t = tonumber(p.timestamp) or 0 }
                end
            end
        end
    end
    pcall(chunk, 1, 9)
    pcall(function() require("socket").sleep(0.4) end)
    pcall(chunk, 10, 18)
    table.sort(track, function(a, b) return a.t < b.t end)
    return {
        lat = cur.latitude, lon = cur.longitude, alt = tonumber(cur.altitude) or 0,
        vel = tonumber(cur.velocity) or 0, vis = type(cur.visibility) == "string" and cur.visibility or "?",
        footprint = tonumber(cur.footprint), t = now, fetched = os.time(), track = track,
    }
end

H.register("iss", function(on_close)
    local S = H.settings("iss")
    local state = S:readSetting("last") -- cached copy of the last good fetch
    local root, board, lines
    local L = K.layout(1)
    local mapW = math.min(MAPW, L.W - 2 * math.floor(20 * L.u))

    local function drawIss(bb, x, y, s)
        -- cross-hair + ring marker
        local cx, cy = x + s.mx, y + s.my
        bb:paintRect(x, cy, MAPW, 1, BLACK)
        bb:paintRect(cx, y, 1, MAPH, BLACK)
        K.line(bb, cx - 17, cy, cx + 17, cy, 3, WHITE)
        K.line(bb, cx, cy - 17, cx, cy + 17, 3, WHITE)
        bb:paintRoundedRect(cx - 17, cy - 17, 35, 35, BLACK, 17)
        bb:paintRoundedRect(cx - 12, cy - 12, 25, 25, WHITE, 12)
        bb:paintRoundedRect(cx - 7, cy - 7, 15, 15, BLACK, 7)
    end

    local function paintMap(self, bb, x, y)
        bb:blitFrom(worldBitmap(), x, y, 0, 0, MAPW, MAPH)
        bb:paintBorder(x, y, MAPW, MAPH, 2, BLACK)
        if not state then return end
        -- ground track (wraps at the antimeridian)
        local tr = state.track or {}
        local prev
        for i, p in ipairs(tr) do
            local X, Y = px(p.lon), py(p.lat)
            if prev and math.abs(p.lon - prev.lon) < 180 then
                K.line(bb, x + prev.X, y + prev.Y, x + X, y + Y, 5, BLACK)
            elseif prev then
                -- crossing the date line: extend each side to the edge
                local edgeA = (prev.lon > p.lon) and MAPW - 1 or 0
                local edgeB = (prev.lon > p.lon) and 0 or MAPW - 1
                K.line(bb, x + prev.X, y + prev.Y, x + edgeA, y + Y, 5, BLACK)
                K.line(bb, x + edgeB, y + prev.Y, x + X, y + Y, 5, BLACK)
            end
            if i < #tr then
                bb:paintRoundedRect(x + X - 5, y + Y - 5, 11, 11, WHITE, 5)
                bb:paintBorder(x + X - 5, y + Y - 5, 11, 11, 2, BLACK, 5)
            end
            prev = { X = X, Y = Y, lon = p.lon }
        end
        local s = { mx = px(state.lon), my = py(state.lat) }
        drawIss(bb, x, y, s)
        -- label
        local tw = K.text("ISS", 30, false, true)
        local sz = tw:getSize()
        local lx = x + s.mx + 24
        if lx + sz.w + 8 > x + MAPW then lx = x + s.mx - 24 - sz.w end
        local ly = y + s.my - 48
        if ly < y + 2 then ly = y + s.my + 24 end
        bb:paintRect(lx - 4, ly, sz.w + 8, sz.h, WHITE)
        tw:paintTo(bb, lx, ly)
    end

    board = K.board(MAPW, MAPH, paintMap)

    local function mkline(px_, bold, w)
        return TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px_)), bold = bold, max_width = w }
    end
    local infoW = MAPW - 30
    lines = {
        big = mkline(50, true, infoW),
        alt = mkline(38, false, infoW),
        vel = mkline(38, false, infoW),
        vis = mkline(38, false, infoW),
        note = mkline(30, false, infoW),
    }
    local info = VerticalGroup:new{ align = "left" }
    local LeftContainer = require("ui/widget/container/leftcontainer")
    for _i, k in ipairs({ "big", "alt", "vel", "vis", "note" }) do
        local h = lines[k]:getSize().h + math.floor(10 * L.u)
        info[#info + 1] = LeftContainer:new{
            dimen = Geom:new{ w = MAPW, h = h },
            HorizontalGroup:new{ HorizontalSpan:new{ width = math.floor(12 * L.u) }, lines[k] },
        }
    end
    local boardGroup = VerticalGroup:new{ align = "center",
        board,
        VerticalSpan:new{ width = math.floor(24 * L.u) },
        info,
    }

    local function fmtClock(t)
        return os.date("%H:%M:%S", t)
    end

    local function showState(stale, msg)
        if state then
            lines.big:setText(fmtCoord(state.lat, state.lon))
            lines.alt:setText("Altitude   " .. fmtNum(state.alt, 1) .. " km")
            lines.vel:setText("Velocity   " .. fmtNum(state.vel, 0) .. " km/h")
            lines.vis:setText("Visibility: " .. (VIS[state.vis] or state.vis))
            local n = #(state.track or {})
            lines.note:setText((stale and "(cached) " or "") .. "As of " .. fmtClock(state.t) ..
                " local. Track: " .. math.max(0, (n - 1) * 5) .. " min")
        else
            lines.big:setText("No data")
            lines.alt:setText(""); lines.vel:setText(""); lines.vis:setText("")
            lines.note:setText(msg or "")
        end
        if root then root:refresh(true) end
    end

    local function refresh()
        H.work("Locating the ISS...", fetchAll, function(res, err)
            if not res then
                if state then
                    H.info("Could not reach the ISS API (" .. tostring(err) .. ").\nShowing the last known position.", 4)
                    return showState(true)
                end
                H.info("Could not load ISS position (" .. tostring(err) .. ").", 5)
                return showState(false, "Network error: " .. tostring(err))
            end
            state = res
            S:saveSetting("last", state)
            S:flush()
            showState(false)
        end)
    end

    local rowW = L.W - 2 * L.side
    local row = K.row({
        { text = "Refresh", callback = refresh },
        { text = "Exit", callback = function() root:exit() end },
    }, rowW, L.btn, L.gap, 36)
    local status = K.status(L.W, L.status, 30)
    status.set("Equirectangular map, last ~90 min of ground track")
    root = K.root(L, {
        title = "ISS Tracker", status = status, board = boardGroup,
        rows = { HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, row } }, on_close = on_close,
    })
    UIManager:show(root)
    showState(state ~= nil, "Loading...")
    UIManager:nextTick(refresh)
end)

return WidgetContainer:extend{ name = "kt_iss", is_doc_only = false }
