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
            background = Blitbuffer.ColorRGB32(255, 224, 224, 0xFF),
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
        background = Blitbuffer.ColorRGB32(208, 32, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== Peg Solitaire =====
-- ENGINE START
local N = 7
local DIRS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }

-- english: 33 holes (7x7 minus 2x2 corners); european: 37 holes (7x7 minus 3-hole corners)
local function valid(v, r, c)
    if r < 1 or r > N or c < 1 or c > N then return false end
    if v == "european" then
        if r + c <= 3 or r + c >= 13 then return false end
        if c - r >= 5 or r - c >= 5 then return false end
        return true
    end
    return not ((r <= 2 or r >= 6) and (c <= 2 or c >= 6))
end

-- the empty hole at the start, and the hole a perfect game ends in. The English board starts and
-- ends in the centre. On the European board a centre start can never come down to one peg (the
-- mod-3 colouring argument), so it starts two holes above the centre and ends two below it.
local START = { english = { 4, 4 }, european = { 2, 4 } }
local FINISH = { english = { 4, 4 }, european = { 6, 4 } }

local function newBoard(v)
    local g = {}
    for r = 1, N do
        g[r] = {}
        for c = 1, N do g[r][c] = valid(v, r, c) and 1 or 0 end
    end
    local s = START[v] or START.english
    g[s[1]][s[2]] = 2
    return g
end

local function perfect(v, g)
    local f = FINISH[v] or FINISH.english
    return g[f[1]][f[2]] == 1
end

local function copyBoard(g)
    local t = {}
    for r = 1, N do
        t[r] = {}
        for c = 1, N do t[r][c] = g[r][c] end
    end
    return t
end

local function countPegs(g)
    local n = 0
    for r = 1, N do
        for c = 1, N do
            if g[r][c] == 1 then n = n + 1 end
        end
    end
    return n
end

-- peg at (r,c) can jump its neighbour in direction (dr,dc) onto an empty hole
local function canJump(v, g, r, c, dr, dc)
    local tr, tc = r + 2 * dr, c + 2 * dc
    if not valid(v, tr, tc) then return false end -- also keeps the middle cell in range
    return g[r][c] == 1 and g[r + dr][c + dc] == 1 and g[tr][tc] == 2
end

local function anyMoves(v, g)
    for r = 1, N do
        for c = 1, N do
            if g[r][c] == 1 then
                for _, d in ipairs(DIRS) do
                    if canJump(v, g, r, c, d[1], d[2]) then return true end
                end
            end
        end
    end
    return false
end

local function flat(g)
    local t = {}
    for r = 1, N do
        for c = 1, N do t[#t + 1] = g[r][c] end
    end
    return t
end

local function unflat(t)
    local g = {}
    for r = 1, N do
        g[r] = {}
        for c = 1, N do g[r][c] = t[(r - 1) * N + c] or 0 end
    end
    return g
end

local function num(x) return type(x) == "number" and x or 0 end

-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    local st = K.settings("pegsol")
    local variant, g, undo, moves, sel, over = "english", nil, {}, 0, nil, nil
    local stats = { wins = {}, perfect = {} }

    if st then
        local v = st:readSetting("variant")
        if v == "european" then variant = v end
        local gr = st:readSetting("grid")
        if type(gr) == "table" and #gr == N * N then g = unflat(gr) end
        local us = st:readSetting("undo")
        if type(us) == "table" then
            for _, s in ipairs(us) do
                if type(s) == "table" and #s == N * N then undo[#undo + 1] = unflat(s) end
            end
        end
        moves = num(st:readSetting("moves"))
        local o = st:readSetting("over")
        if o == "won" or o == "stuck" then over = o end
        local s = st:readSetting("stats")
        if type(s) == "table" then
            if type(s.wins) == "table" then stats.wins = s.wins end
            if type(s.perfect) == "table" then stats.perfect = s.perfect end
        end
    end
    if not g then g = newBoard(variant) end

    local function save()
        if not st then return end
        pcall(function()
            local u = {}
            for i, s in ipairs(undo) do u[i] = flat(s) end
            st:saveSetting("variant", variant)
            st:saveSetting("grid", flat(g))
            st:saveSetting("undo", u)
            st:saveSetting("moves", moves)
            st:saveSetting("over", over or "none")
            st:saveSetting("stats", stats)
            st:flush()
        end)
    end

    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local cell = math.floor(L.board / N)
    local root
    local row1, row2

    local function updateStatus()
        local t
        local pegs = countPegs(g)
        if over == "won" then
            if variant == "european" then
                t = perfect(variant, g) and "PERFECT! Last peg opposite the start" or "Solved - 1 peg left, not opposite the start"
            else
                t = perfect(variant, g) and "PERFECT! Last peg in the centre" or "Solved - 1 peg left, not the centre"
            end
        elseif over == "stuck" then
            t = string.format("No moves left - %d pegs remain", pegs)
        elseif sel then
            t = "Now tap a highlighted hole"
        else
            t = string.format("Pegs %d   Moves %d   Wins %d", pegs, moves, num(stats.wins[variant]))
        end
        status.set(t)
    end

    local function syncVariantButtons()
        K.setBtn(row2.buttons[1], "English 33", variant == "english")
        K.setBtn(row2.buttons[2], "European 37", variant == "european")
    end

    local function newGame(v)
        variant = v or variant
        g, undo, moves, sel, over = newBoard(variant), {}, 0, nil, nil
        syncVariantButtons()
        updateStatus(); save(); root:refresh(true)
    end

    local function doUndo()
        if over == "won" or #undo == 0 then return end
        g = table.remove(undo)
        moves = moves - 1
        sel, over = nil, nil
        updateStatus(); save(); root:refresh()
    end

    local function onTap(_, bx, by)
        if over then return end
        local c = math.floor(bx / cell) + 1
        local r = math.floor(by / cell) + 1
        if r < 1 or r > N or c < 1 or c > N or not valid(variant, r, c) then
            sel = nil
        elseif sel and sel.r == r and sel.c == c then
            sel = nil -- tap the chosen peg again to cancel
        elseif g[r][c] == 1 then
            sel = { r = r, c = c }
        elseif sel and g[r][c] == 2 then
            local dr, dc = r - sel.r, c - sel.c
            if math.abs(dr) + math.abs(dc) == 2 and (dr == 0 or dc == 0) then
                local ur, uc = dr / 2, dc / 2
                if canJump(variant, g, sel.r, sel.c, ur, uc) then
                    undo[#undo + 1] = copyBoard(g)
                    g[sel.r][sel.c] = 2
                    g[sel.r + ur][sel.c + uc] = 2
                    g[r][c] = 1
                    moves = moves + 1
                    if countPegs(g) == 1 then
                        over = "won"
                        stats.wins[variant] = num(stats.wins[variant]) + 1
                        if perfect(variant, g) then
                            stats.perfect[variant] = num(stats.perfect[variant]) + 1
                        end
                    elseif not anyMoves(variant, g) then
                        over = "stuck"
                    end
                end
            end
            sel = nil
        else
            sel = nil
        end
        updateStatus(); save(); root:refresh()
    end

    local function paint(self, bb, x, y)
        local R = math.floor(cell * 0.36)
        local ring = math.max(4, math.floor(7 * L.u))
        local targets = {}
        if sel then
            for _, d in ipairs(DIRS) do
                if canJump(variant, g, sel.r, sel.c, d[1], d[2]) then
                    targets[#targets + 1] = { r = sel.r + 2 * d[1], c = sel.c + 2 * d[2] }
                end
            end
        end
        local function ctr(r, c)
            return x + (c - 1) * cell + math.floor(cell / 2), y + (r - 1) * cell + math.floor(cell / 2)
        end
        for r = 1, N do
            for c = 1, N do
                if valid(variant, r, c) then
                    local cx, cy = ctr(r, c)
                    bb:paintCircle(cx, cy, R, Blitbuffer.COLOR_GRAY_5, math.max(3, math.floor(3 * L.u))) -- hole outline
                    if g[r][c] == 1 then
                        local KK = package.loaded["ktkit"]
                        if KK then KK.circle(bb, cx, cy, R, KK.BLACK); KK.circle(bb, cx, cy, R - 4, KK.C.purple); KK.circle(bb, cx - math.floor(R / 3), cy - math.floor(R / 3), math.floor(R / 5), KK.C.lpurple)
                        else
                        bb:paintCircle(cx, cy, R, BLACK)
                        bb:paintCircle(cx - math.floor(R / 3), cy - math.floor(R / 3), math.floor(R / 5), Blitbuffer.COLOR_GRAY_5)
                        end
                    end
                end
            end
        end
        for _, t in ipairs(targets) do
            local cx, cy = ctr(t.r, t.c)
            bb:paintCircle(cx, cy, R, BLACK, ring)
        end
        if sel then
            local cx, cy = ctr(sel.r, sel.c)
            bb:paintCircle(cx, cy, R + 2 * ring, BLACK, ring)
        end
    end

    local board = K.board(cell * N, cell * N, paint, onTap)

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    row1 = K.row({
        { text = "New Game", callback = function() newGame() end },
        { text = "Undo", callback = doUndo },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    row2 = K.row({
        { text = "English 33", callback = function() newGame("english") end },
        { text = "European 37", callback = function() newGame("european") end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Peg Solitaire", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    syncVariantButtons()
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
