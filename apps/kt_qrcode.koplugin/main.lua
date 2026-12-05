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

-- ===== QR Code =====
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local QRWidget = require("ui/widget/qrwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")

local HISTORY_MAX = 10
local PAD = 40 -- white quiet zone around the code, px

-- UTF-8 safe truncation to at most n bytes
local function cut(s, n)
    if #s <= n then return s end
    local p = n
    while p > 0 and s:byte(p + 1) >= 128 and s:byte(p + 1) < 192 do p = p - 1 end
    return s:sub(1, p)
end

local function short(s, n)
    s = (s:gsub("%s+", " "))
    if #s > n then return cut(s, n - 3) .. "..." end
    return s
end

-- Wi-Fi QR payload: \ ; , : " must be backslash-escaped in SSID and password
local function wifiEsc(s)
    return (s:gsub('[\\;,:"]', "\\%0"))
end

local function wifiPayload(ssid, sec, pw)
    if sec == "None" then
        return "WIFI:T:nopass;S:" .. wifiEsc(ssid) .. ";;"
    end
    return "WIFI:T:" .. sec .. ";S:" .. wifiEsc(ssid) .. ";P:" .. wifiEsc(pw) .. ";;"
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.qrcode = function(on_close)
    local st = K.settings("qrcode")
    local history = {}
    if st then
        local saved = st:readSetting("history")
        if type(saved) == "table" then
            for _, e in ipairs(saved) do
                if type(e) == "table" and type(e.data) == "string" and #history < HISTORY_MAX then
                    history[#history + 1] = { kind = e.kind, label = e.label or e.data, data = e.data }
                end
            end
        end
    end
    local function saveHistory()
        if not st then return end
        pcall(function()
            st:saveSetting("history", history)
            st:flush()
        end)
    end
    local function addHistory(kind, label, data)
        for i = #history, 1, -1 do
            if history[i].data == data then table.remove(history, i) end
        end
        table.insert(history, 1, { kind = kind, label = label, data = data })
        while #history > HISTORY_MAX do table.remove(history) end
        saveHistory()
    end

    local L = K.layout(0)
    local function full() return L.W - 2 * L.side end
    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, w, HorizontalSpan:new{ width = L.side } }
    end

    local current
    local showMain, showText, showWifi, showHistory, showQR
    local wifi = { ssid = "", sec = "WPA", pw = "" }

    local function exitApp()
        if current then UIManager:close(current) end
        current = nil
        on_close()
    end
    local function show(w, mode)
        if current then UIManager:close(current) end
        current = w
        UIManager:show(w)
        UIManager:setDirty(w, mode or "ui")
    end
    -- o.board(h) returns the board widget for exactly h px; rows are measured so the page fills the screen
    local function screen(o)
        local status = K.status(L.W, L.status, 36)
        status.set(o.status or " ")
        local rows, used = {}, 0
        for i, r in ipairs(o.rows) do
            rows[i] = indent(r)
            used = used + rows[i]:getSize().h + L.gap
        end
        local bh = L.H - L.header - L.status - L.gap - used
        return K.root(L, {
            title = o.title, status = status, board = o.board(bh), rows = rows,
            on_close = o.on_close or exitApp,
        })
    end

    showMain = function()
        local hint = TextBoxWidget:new{
            text = "Make a QR code from text, a web address or a Wi-Fi network. "
                .. "Phones and cameras scan it straight from the screen.",
            face = Font:getFace("cfont", K.fs(38)), width = full(), alignment = "center",
        }
        show(screen({
            title = "QR Code", status = "What should the code contain?",
            board = function(bh) return CenterContainer:new{ dimen = Geom:new{ w = L.W, h = bh }, hint } end,
            rows = {
                K.row({
                    { text = "Text / URL", callback = function() showText() end },
                    { text = "Wi-Fi", callback = function() showWifi() end },
                }, full(), L.btn, L.gap, 36),
                K.row({
                    { text = "History", callback = function() showHistory() end },
                    { text = "Exit", callback = exitApp },
                }, full(), L.btn, L.gap, 36),
            },
        }), "full")
    end

    showQR = function(entry, backFn)
        local function board(bh)
            local qsize = math.min(full() - 2 * PAD, bh - 2 * PAD)
            local qr = QRWidget:new{ text = entry.data, width = qsize, height = qsize }
            return FrameContainer:new{
                background = Blitbuffer.COLOR_WHITE, bordersize = 0, padding = 0, margin = 0,
                CenterContainer:new{ dimen = Geom:new{ w = full(), h = bh }, qr },
            }
        end
        show(screen({
            title = "Scan me", status = entry.label, board = board, on_close = backFn,
            rows = {
                K.row({
                    { text = "Back", callback = function() backFn() end },
                    { text = "Exit", callback = exitApp },
                }, full(), L.btn, L.gap, 36),
            },
        }), "full")
    end

    showText = function()
        local d
        d = InputDialog:new{
            title = "Text or web address",
            input = "", input_hint = "https://... or any text",
            buttons = { {
                { text = "Cancel", id = "close", callback = function() UIManager:close(d) end },
                { text = "Make QR", is_enter_default = true, callback = function()
                    local text = (d:getInputText() or ""):match("^%s*(.-)%s*$")
                    if text == "" then
                        UIManager:show(InfoMessage:new{ text = "Type some text first." })
                        return
                    end
                    UIManager:close(d)
                    local label = short(text, 60)
                    addHistory("text", label, text)
                    showQR({ kind = "text", label = label, data = text }, function() showMain() end)
                end },
            } },
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    local function editWifi(field, title, hint, secret)
        local d
        local now = wifi[field] ~= "" and (secret and "hidden" or wifi[field]) or nil
        d = InputDialog:new{
            title = title, input = "", input_hint = now and (hint .. "  (now " .. now .. ")") or hint,
            text_type = secret and "password" or nil,
            buttons = { {
                { text = "Cancel", id = "close", callback = function() UIManager:close(d) end },
                { text = "OK", is_enter_default = true, callback = function()
                    local typed = d:getInputText() or ""
                    if typed ~= "" then wifi[field] = typed end -- blank keeps the current value
                    UIManager:close(d)
                    showWifi()
                end },
            } },
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    showWifi = function()
        local ssidText = wifi.ssid ~= "" and short(wifi.ssid, 26) or "tap to enter"
        local rows = {
            K.row({ { text = "Network: " .. ssidText, callback = function()
                editWifi("ssid", "Network name (SSID)", "Wi-Fi name")
            end } }, full(), L.btn, L.gap, 34),
            K.row({
                { text = "WPA", invert = wifi.sec == "WPA", callback = function() wifi.sec = "WPA"; showWifi() end },
                { text = "WEP", invert = wifi.sec == "WEP", callback = function() wifi.sec = "WEP"; showWifi() end },
                { text = "None", invert = wifi.sec == "None", callback = function() wifi.sec = "None"; showWifi() end },
            }, full(), L.btn, L.gap, 34),
        }
        if wifi.sec ~= "None" then
            local pwText = wifi.pw ~= "" and string.rep("*", math.min(#wifi.pw, 12)) or "tap to enter"
            rows[#rows + 1] = K.row({ { text = "Password: " .. pwText, callback = function()
                editWifi("pw", "Wi-Fi password", "password", true)
            end } }, full(), L.btn, L.gap, 34)
        end
        rows[#rows + 1] = K.row({
            { text = "Back", callback = function() showMain() end },
            { text = "Make QR", callback = function()
                if wifi.ssid == "" then
                    UIManager:show(InfoMessage:new{ text = "Enter the network name first." })
                    return
                end
                if wifi.sec ~= "None" and wifi.pw == "" then
                    UIManager:show(InfoMessage:new{ text = "Enter the password, or choose None." })
                    return
                end
                local payload = wifiPayload(wifi.ssid, wifi.sec, wifi.pw)
                local label = "Wi-Fi: " .. short(wifi.ssid, 30)
                addHistory("wifi", label, payload)
                showQR({ kind = "wifi", label = label, data = payload }, function() showWifi() end)
            end },
            { text = "Exit", callback = exitApp },
        }, full(), L.btn, L.gap, 34)

        local hint = TextBoxWidget:new{
            text = "Enter the network name and password. Choose the security type your router uses (most home networks are WPA).",
            face = Font:getFace("cfont", K.fs(32)), width = full(), alignment = "center",
        }
        show(screen({
            title = "Wi-Fi QR", status = "Wi-Fi network", rows = rows,
            board = function(bh) return CenterContainer:new{ dimen = Geom:new{ w = L.W, h = bh }, hint } end,
            on_close = function() showMain() end,
        }), "full")
    end

    showHistory = function()
        local bottom = K.row({
            { text = "Back", callback = function() showMain() end },
            { text = "Clear all", callback = function()
                history = {}
                saveHistory()
                showHistory()
            end },
            { text = "Exit", callback = exitApp },
        }, full(), L.btn, L.gap, 34)
        -- entries live in the board (top-down), so the list starts right under the status line
        local function board(bh)
            if #history == 0 then
                return CenterContainer:new{ dimen = Geom:new{ w = L.W, h = bh }, TextBoxWidget:new{
                    text = "No codes yet. Make one from the main menu.",
                    face = Font:getFace("cfont", K.fs(36)), width = full(), alignment = "center",
                } }
            end
            local list = VerticalGroup:new{ align = "center" }
            local used = 0
            for _, e in ipairs(history) do
                local row = indent(K.row({ { text = e.label, callback = function()
                    showQR(e, function() showHistory() end)
                end } }, full(), 90, 0, 32))
                list[#list + 1] = row
                list[#list + 1] = VerticalSpan:new{ width = L.gap }
                used = used + row:getSize().h + L.gap
            end
            -- filler so the buttons stay at the bottom (measure before adding: getSize caches offsets)
            if bh > used then list[#list + 1] = VerticalSpan:new{ width = bh - used } end
            return list
        end
        show(screen({
            title = "History", status = "Last " .. HISTORY_MAX .. " codes, newest first",
            board = board, rows = { bottom }, on_close = function() showMain() end,
        }), "full")
    end

    showMain()
end

return WidgetContainer:extend{ name = "kt_qrcode", is_doc_only = false }
