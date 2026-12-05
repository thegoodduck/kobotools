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

-- ===== Bulls & Cows =====
local CODE_LEN = 4

-- bulls = right digit in right place, cows = right digit in wrong place
local function score(guess, code)
    local bulls, common = 0, 0
    for i = 1, CODE_LEN do
        if guess[i] == code[i] then bulls = bulls + 1 end
        for j = 1, CODE_LEN do
            if guess[i] == code[j] then common = common + 1 end
        end
    end
    return bulls, common - bulls
end

local function plural(n, word)
    return string.format("%d %s%s", n, word, n == 1 and "" or "s")
end

local function randomCode()
    local digits = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 }
    for i = 10, 2, -1 do
        local j = math.random(i)
        digits[i], digits[j] = digits[j], digits[i]
    end
    return { digits[1], digits[2], digits[3], digits[4] }
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bullscows = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("bullscows")
    local L = K.layout(5)
    local BW, BH = L.W - 2 * L.side, L.board
    local ENTRY_H = math.floor(120 * L.u)
    local LINE_H = math.floor(54 * L.u)
    local status = K.status(L.W, L.status, 36)
    local root

    local code, history, entry, won = nil, {}, {}, false
    local best, games, wins = nil, 0, 0

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("code", code)
            st:saveSetting("history", history)
            st:saveSetting("won", won)
            st:saveSetting("best", best)
            st:saveSetting("games", games)
            st:saveSetting("wins", wins)
            st:flush()
        end)
    end

    local function newGame()
        code = randomCode()
        history, entry, won = {}, {}, false
        games = games + 1
        save()
    end

    if st then
        best = st:readSetting("best")
        games = st:readSetting("games") or 0
        wins = st:readSetting("wins") or 0
        local c = st:readSetting("code")
        local h = st:readSetting("history")
        if type(c) == "table" and #c == CODE_LEN and type(h) == "table" then
            code, history = c, h
            won = st:readSetting("won") == true
        end
    end
    if not code then newGame() end

    local function updateStatus(extra)
        if extra then
            status.set(extra)
        elseif won then
            status.set(string.format("Solved in %d %s!  Best %s", #history,
                #history == 1 and "guess" or "guesses", best and tostring(best) or "-"))
        else
            status.set(string.format("Guess %d   Best %s   Wins %d", #history + 1,
                best and tostring(best) or "-", wins))
        end
    end

    local textCache = {}
    local function tw(text, px, bold)
        local key = text .. "|" .. px .. "|" .. tostring(bold)
        local t = textCache[key]
        if not t then
            t = TextWidget:new{ text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold }
            textCache[key] = t
        end
        return t
    end

    local function paint(self, bb, x, y)
        local histH = BH - ENTRY_H
        bb:paintRect(x, y + histH - 2, BW, 3, Blitbuffer.COLOR_GRAY_7)
        -- history: newest at the bottom, last N that fit
        local top = math.floor(8 * L.u)
        local fit = math.floor((histH - top) / LINE_H)
        if #history > fit then
            top = math.floor(40 * L.u)
            fit = math.floor((histH - top) / LINE_H)
            local t = tw(string.format("(%d earlier)", #history - fit), 26, false)
            local s = t:getSize()
            t:paintTo(bb, x + math.floor((BW - s.w) / 2), y + math.floor(4 * L.u))
        end
        local first = math.max(1, #history - fit + 1)
        local row = 0
        for i = first, #history do
            local h = history[i]
            local ly = y + top + row * LINE_H
            row = row + 1
            local num = tw(string.format("%2d.", i), 34, false)
            num:paintTo(bb, x + math.floor(24 * L.u), ly + math.floor((LINE_H - num:getSize().h) / 2))
            local digits = tw(string.format("%d  %d  %d  %d", h.g[1], h.g[2], h.g[3], h.g[4]), 40, true)
            digits:paintTo(bb, x + math.floor(110 * L.u), ly + math.floor((LINE_H - digits:getSize().h) / 2))
            local res
            if h.b == CODE_LEN then
                res = "Solved!"
            elseif h.b == 0 and h.c == 0 then
                res = "nothing"
            else
                res = plural(h.b, "bull") .. ", " .. plural(h.c, "cow")
            end
            local rt = tw(res, 32, false)
            local rs = rt:getSize()
            local rx = x + BW - math.floor(24 * L.u) - rs.w
            rt:paintTo(bb, rx, ly + math.floor((LINE_H - rs.h) / 2))
            -- coloured clue pegs: green = bull, yellow = cow, grey = miss
            local KK = package.loaded["ktkit"]
            if KK then
                local pr = math.floor(LINE_H * 0.16)
                for k = 1, CODE_LEN do
                    local c = k <= h.b and KK.C.green or (k <= h.b + h.c and KK.C.yellow or KK.LIGHT)
                    KK.circle(bb, rx - math.floor(20 * L.u) - (CODE_LEN - k) * (2 * pr + 6) - pr, ly + math.floor(LINE_H / 2), pr, c)
                end
            end
        end
        if #history == 0 then
            local t = tw("Enter 4 different digits, then OK", 32, false)
            local s = t:getSize()
            t:paintTo(bb, x + math.floor((BW - s.w) / 2), y + math.floor(histH / 2) - math.floor(s.h / 2))
        end
        -- entry boxes
        local bw, bh, gap = math.floor(120 * L.u), math.floor(92 * L.u), math.floor(16 * L.u)
        local total = CODE_LEN * bw + (CODE_LEN - 1) * gap
        local sx = x + math.floor((BW - total) / 2)
        local sy = y + histH + math.floor((ENTRY_H - bh) / 2)
        for i = 1, CODE_LEN do
            local bxp = sx + (i - 1) * (bw + gap)
            bb:paintRoundedRect(bxp, sy, bw, bh, entry[i] and WHITE or Blitbuffer.COLOR_GRAY_E, math.floor(12 * L.u))
            bb:paintBorder(bxp, sy, bw, bh, math.floor(4 * L.u), BLACK, math.floor(12 * L.u))
            if entry[i] then
                local t = tw(tostring(entry[i]), 58, true)
                local s = t:getSize()
                t:paintTo(bb, bxp + math.floor((bw - s.w) / 2), sy + math.floor((bh - s.h) / 2))
            end
        end
    end

    local board = K.board(BW, BH, paint, nil)

    local function digitPress(d)
        if won then
            updateStatus("Solved! Press New Game to play again")
            root:refresh(false)
            return
        end
        if #entry >= CODE_LEN then return end
        for _, e in ipairs(entry) do
            if e == d then
                updateStatus("Digits must be different")
                root:refresh(false)
                return
            end
        end
        entry[#entry + 1] = d
        updateStatus(string.format("Typed %d of %d digits", #entry, CODE_LEN))
        root:refresh(false)
    end

    local function delPress()
        if won or #entry == 0 then return end
        entry[#entry] = nil
        updateStatus(string.format("Typed %d of %d digits", #entry, CODE_LEN))
        root:refresh(false)
    end

    local function okPress()
        if won then
            updateStatus("Solved! Press New Game to play again")
            root:refresh(false)
            return
        end
        if #entry < CODE_LEN then
            updateStatus(string.format("Need %d digits (have %d)", CODE_LEN, #entry))
            root:refresh(false)
            return
        end
        local g = { entry[1], entry[2], entry[3], entry[4] }
        local b, c = score(g, code)
        history[#history + 1] = { g = g, b = b, c = c }
        entry = {}
        if b == CODE_LEN then
            won = true
            wins = wins + 1
            local n = #history
            if not best or n < best then best = n end
        end
        save()
        updateStatus()
        root:refresh(won)
    end

    local function digitRow(ds)
        local specs = {}
        for _, d in ipairs(ds) do
            specs[#specs + 1] = { text = tostring(d), callback = function() digitPress(d) end }
        end
        return specs
    end

    local function padRow(specs)
        return K.row(specs, BW, L.btn, L.gap, 56)
    end

    local rows = {
        padRow(digitRow({ 1, 2, 3 })),
        padRow(digitRow({ 4, 5, 6 })),
        padRow(digitRow({ 7, 8, 9 })),
        padRow({
            { text = "Del", callback = delPress },
            { text = "0", callback = function() digitPress(0) end },
            { text = "OK", callback = okPress, invert = true },
        }),
        K.row({
            { text = "New Game", callback = function()
                newGame()
                updateStatus()
                root:refresh(true)
            end },
            { text = "Exit", callback = function() root:exit() end },
        }, BW, L.btn, L.gap, 36),
    }

    root = K.root(L, {
        title = "Bulls & Cows", status = status, board = board,
        rows = rows, on_close = on_close,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_bullscows", is_doc_only = false }
