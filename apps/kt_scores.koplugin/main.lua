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
            background = Blitbuffer.ColorRGB32(242, 230, 216, 0xFF),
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
        background = Blitbuffer.ColorRGB32(139, 80, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Score Keeper =====
local ConfirmBox = require("ui/widget/confirmbox")
local InputDialog = require("ui/widget/inputdialog")

local MAXHIST = 50

local function clampPx(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.scores = function(on_close)
    local st = K.settings("scores")
    local players, round, hist = {}, 1, {}
    do
        local ps = st and st:readSetting("players")
        if type(ps) == "table" and #ps >= 2 and #ps <= 8 then
            for i, p in ipairs(ps) do
                if type(p) ~= "table" then p = {} end
                players[i] = { name = tostring(p.name or ("Player " .. i)), score = tonumber(p.score) or 0 }
            end
        else
            players = { { name = "Player 1", score = 0 }, { name = "Player 2", score = 0 } }
        end
        local r = st and st:readSetting("round")
        round = tonumber(r) or 1
        local h = st and st:readSetting("hist")
        if type(h) == "table" then hist = h end
    end

    local L0 = K.layout(2)
    local BW = L0.W - 2 * L0.side
    local render, showSetup, setupRoot, root
    local setCount, rename

    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L0.side }, w }
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("players", players)
            st:saveSetting("round", round)
            st:saveSetting("hist", hist)
            st:flush()
        end)
    end

    local function copyPlayers(src)
        local c = {}
        for i, p in ipairs(src) do c[i] = { name = p.name, score = p.score } end
        return c
    end

    -- every change is recorded first so Undo can restore the whole table
    local function change(fn)
        table.insert(hist, { round = round, players = copyPlayers(players) })
        if #hist > MAXHIST then table.remove(hist, 1) end
        fn()
        save()
        render()
    end

    local function bump(i, d)
        change(function() players[i].score = players[i].score + d end)
    end

    local function nextRound(d)
        if round + d < 1 then return end
        change(function() round = round + d end)
    end

    local function undo()
        local s = table.remove(hist)
        if not s then return end
        round, players = s.round, s.players
        save()
        render()
    end

    local function reset()
        local box
        box = ConfirmBox:new{
            text = "Set every score to 0 and the round to 1?\n(Undo can bring them back.)",
            ok_text = "Reset",
            ok_callback = function()
                change(function()
                    for _, p in ipairs(players) do p.score = 0 end
                    round = 1
                end)
            end,
        }
        UIManager:show(box)
    end

    render = function()
        local L = K.layout(2)
        local n = #players
        local avail = L.H - L.header - L.status - L.gap - 2 * (L.btn + L.gap) - L.bottom
        local rh = math.floor((avail - (n - 1) * L.gap) / n)
        local nameW = math.floor(BW * 0.34)
        local scorePx = clampPx(math.floor(rh * 0.42), 48, 130)
        local namePx = clampPx(math.floor(rh * 0.2), 28, 44)
        local btnPx = clampPx(math.floor(rh * 0.3), 34, 56)

        local board = VerticalGroup:new{ align = "center" }
        for i, p in ipairs(players) do
            local idx = i
            local nameTW = TextWidget:new{ text = p.name, face = Font:getFace("cfont", K.fs(namePx)),
                bold = true, max_width = nameW - 20 }
            local scoreTW = TextWidget:new{ text = tostring(p.score), face = Font:getFace("cfont", K.fs(scorePx)),
                bold = true }
            local block = CenterContainer:new{
                dimen = Geom:new{ w = nameW, h = rh },
                VerticalGroup:new{ align = "center", nameTW, scoreTW },
            }
            local btns = K.row({
                { text = "-1", callback = function() bump(idx, -1) end },
                { text = "+1", callback = function() bump(idx, 1) end, invert = true },
                { text = "+5", callback = function() bump(idx, 5) end },
            }, BW - nameW - L.gap, rh, L.gap, btnPx)
            board[#board + 1] = HorizontalGroup:new{ block, HorizontalSpan:new{ width = L.gap }, btns }
            if i < n then board[#board + 1] = VerticalSpan:new{ width = L.gap } end
        end

        local nav1 = K.row({
            { text = "Undo", callback = undo },
            { text = "Round -", callback = function() nextRound(-1) end },
            { text = "Round +", callback = function() nextRound(1) end },
        }, BW, L.btn, L.gap, 34)
        nav1.buttons[1].enabled = #hist > 0
        local nav2 = K.row({
            { text = "Setup", callback = function() showSetup() end },
            { text = "Reset", callback = reset },
            { text = "Exit", callback = function() root:exit() end },
        }, BW, L.btn, L.gap, 34)

        local status = K.status(L.W, L.status, 36)
        status.set("Round " .. round .. "   -   " .. n .. " players")
        local old = root
        root = K.root(L, {
            title = "Scores",
            status = status,
            board = indent(board),
            rows = { indent(nav1), indent(nav2) },
            on_close = on_close,
        })
        if old then UIManager:close(old) end
        UIManager:show(root)
        root:refresh(false)
    end

    rename = function(i)
        local dlg
        dlg = InputDialog:new{
            title = "Name for player " .. i,
            input = players[i].name,
            buttons = {{
                { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                { text = "Save", is_enter_default = true, callback = function()
                    local v = dlg:getInputText() or ""
                    v = v:gsub("^%s+", ""):gsub("%s+$", "")
                    UIManager:close(dlg)
                    if v ~= "" then
                        players[i].name = v:sub(1, 20)
                        save()
                        showSetup()
                    end
                end },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    setCount = function(c)
        if c < 2 or c > 8 then return end
        while #players < c do players[#players + 1] = { name = "Player " .. (#players + 1), score = 0 } end
        while #players > c do table.remove(players) end
        save()
        showSetup()
    end

    showSetup = function()
        local L = K.layout(2)
        local n = #players
        local rows = {}
        local cnt = K.row({
            { text = "-", callback = function() setCount(n - 1) end },
            { text = n .. " players", callback = function() end },
            { text = "+", callback = function() setCount(n + 1) end },
        }, BW, L.btn, L.gap, 40)
        cnt.buttons[2].enabled = false
        rows[#rows + 1] = indent(cnt)
        for i, p in ipairs(players) do
            local idx = i
            rows[#rows + 1] = indent(K.row({
                { text = i .. ".  " .. p.name .. "   (tap to rename)", callback = function() rename(idx) end },
            }, BW, 96, L.gap, 34))
        end
        rows[#rows + 1] = indent(K.row({
            { text = "Done", callback = function() setupRoot:exit() end, invert = true },
        }, BW, L.btn, L.gap, 40))
        local old = setupRoot
        local sst = K.status(L.W, L.status, 34)
        sst.set("Tap a name to rename. Two to eight players.")
        setupRoot = K.root(L, {
            title = "Players",
            status = sst,
            board = VerticalSpan:new{ width = L.gap },
            rows = rows,
            on_close = function() render() end,
        })
        if old then UIManager:close(old) end
        UIManager:show(setupRoot)
        setupRoot:refresh(false)
    end

    render()
end

return WidgetContainer:extend{ name = "kt_scores", is_doc_only = false }
