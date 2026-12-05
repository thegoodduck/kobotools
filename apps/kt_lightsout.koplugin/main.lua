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
            background = Blitbuffer.ColorRGB32(221, 245, 221, 0xFF),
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
        background = Blitbuffer.ColorRGB32(32, 144, 48, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Lights Out =====
local N = 5
local MAXLEVEL = 20

local function press(g, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    g[i] = 1 - g[i]
    if r > 0 then g[i - N] = 1 - g[i - N] end
    if r < N - 1 then g[i + N] = 1 - g[i + N] end
    if c > 0 then g[i - 1] = 1 - g[i - 1] end
    if c < N - 1 then g[i + 1] = 1 - g[i + 1] end
end

local function countOn(g)
    local n = 0
    for i = 1, N * N do n = n + g[i] end
    return n
end

local function copy(g)
    local c = {}
    for i = 1, N * N do c[i] = g[i] end
    return c
end

-- Solve A x = state over GF(2). Returns the minimum-weight solution (list of cell indices) or nil.
local function solve(state)
    local n = N * N
    local M = {}
    for j = 1, n do -- row j = equation for cell j: sum of presses that affect it = state[j]
        local row = {}
        for k = 1, n + 1 do row[k] = 0 end
        M[j] = row
    end
    for p = 1, n do
        local t = {}
        for i = 1, n do t[i] = 0 end
        press(t, p)
        for j = 1, n do M[j][p] = t[j] end
    end
    for j = 1, n do M[j][n + 1] = state[j] end
    local pivot_of, r = {}, 1
    local is_pivot = {}
    for col = 1, n do
        local sel
        for i = r, n do if M[i][col] == 1 then sel = i; break end end
        if sel then
            M[r], M[sel] = M[sel], M[r]
            for i = 1, n do
                if i ~= r and M[i][col] == 1 then
                    for k = col, n + 1 do M[i][k] = (M[i][k] + M[r][k]) % 2 end
                end
            end
            pivot_of[col] = r
            is_pivot[col] = true
            r = r + 1
        end
    end
    for i = r, n do if M[i][n + 1] == 1 then return nil end end -- unsolvable
    local free = {}
    for col = 1, n do if not is_pivot[col] then free[#free + 1] = col end end
    local function build(fv)
        local x = {}
        for col = 1, n do x[col] = 0 end
        for _, f in ipairs(fv) do x[f] = 1 end
        for col = 1, n do
            if is_pivot[col] then
                local row = M[pivot_of[col]]
                local v = row[n + 1]
                for _, f in ipairs(free) do
                    if row[f] == 1 and x[f] == 1 then v = (v + 1) % 2 end
                end
                x[col] = v
            end
        end
        return x
    end
    local best, bw
    for mask = 0, 2 ^ #free - 1 do
        local fv = {}
        for k = 1, #free do
            if math.floor(mask / 2 ^ (k - 1)) % 2 == 1 then fv[#fv + 1] = free[k] end
        end
        local x = build(fv)
        local w = 0
        for i = 1, n do w = w + x[i] end
        if not bw or w < bw then best, bw = x, w end
    end
    local out = {}
    for i = 1, n do if best[i] == 1 then out[#out + 1] = i end end
    return out
end

local function scramble(level)
    local k = math.min(2 + level, 14)
    while true do
        local g = {}
        for i = 1, N * N do g[i] = 0 end
        local cells = {}
        for i = 1, N * N do cells[i] = i end
        for i = 1, k do
            local j = math.random(i, N * N)
            cells[i], cells[j] = cells[j], cells[i]
            press(g, cells[i])
        end
        if countOn(g) >= 2 then return g end
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lightsout = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("lightsout")
    local level, bests = 1, {}
    local G, start, moves, par, solved, hint = nil, nil, 0, 0, false, nil
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local root

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("level", level)
            st:saveSetting("bests", bests)
            st:saveSetting("grid", G)
            st:saveSetting("start", start)
            st:saveSetting("moves", moves)
            st:flush()
        end)
    end

    local function updateStatus()
        local t
        if solved then
            t = string.format("Solved in %d move%s (par %d)", moves, moves == 1 and "" or "s", par)
            if bests[level] then t = t .. "  best " .. bests[level] end
        else
            t = string.format("Level %d   Moves %d   Lit %d", level, moves, countOn(G))
        end
        status.set(t)
    end

    local function setPuzzle(g)
        start, G = copy(g), copy(g)
        moves, solved, hint = 0, false, nil
        local sol = solve(G)
        par = sol and #sol or 0
    end

    local function newPuzzle()
        setPuzzle(scramble(level))
    end

    if st then
        level = st:readSetting("level") or 1
        if level < 1 or level > MAXLEVEL then level = 1 end
        bests = st:readSetting("bests") or {}
        local g, s = st:readSetting("grid"), st:readSetting("start")
        if type(g) == "table" and #g == N * N and type(s) == "table" and #s == N * N and countOn(g) > 0 then
            setPuzzle(s)
            G = copy(g)
            moves = st:readSetting("moves") or 0
        end
    end
    if not G then newPuzzle() end

    local function paint(self, bb, x, y)
        local cell = math.floor(L.board / N)
        local ox = math.floor((L.board - cell * N) / 2)
        local gap = math.floor(10 * L.u)
        for i = 1, N * N do
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            local cx, cy = x + ox + c * cell, y + r * cell
            local on = G[i] == 1
            local KK = package.loaded["ktkit"]
            if KK then KK.fill(bb, cx + gap, cy + gap, cell - 2 * gap, cell - 2 * gap, on and KK.C.yellow or KK.C.navy)
            else bb:paintRect(cx + gap, cy + gap, cell - 2 * gap, cell - 2 * gap, on and BLACK or Blitbuffer.COLOR_GRAY_E) end
            bb:paintBorder(cx + gap, cy + gap, cell - 2 * gap, cell - 2 * gap, 4, BLACK)
            if on then
                -- inner highlight so lit tiles read clearly
                bb:paintBorder(cx + gap + 12, cy + gap + 12, cell - 2 * gap - 24, cell - 2 * gap - 24, 3, Blitbuffer.COLOR_GRAY_5)
            end
            if hint == i then
                local mid = math.floor(cell / 2)
                bb:paintCircle(cx + mid, cy + mid, math.floor(cell * 0.2), on and WHITE or BLACK, math.floor(9 * L.u))
            end
        end
    end

    local function onTap(_, bx, by)
        if solved then return end
        local cell = math.floor(L.board / N)
        local ox = math.floor((L.board - cell * N) / 2)
        local c, r = math.floor((bx - ox) / cell), math.floor(by / cell)
        if bx < ox or c < 0 or c >= N or r < 0 or r >= N then return end
        press(G, r * N + c + 1)
        moves = moves + 1
        hint = nil
        if countOn(G) == 0 then
            solved = true
            if not bests[level] or moves < bests[level] then bests[level] = moves end
        end
        updateStatus()
        save()
        root:refresh(solved)
    end

    local board = K.board(L.board, L.board, paint, onTap)

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local btn_new
    local function fresh()
        newPuzzle(); updateStatus(); save(); root:refresh(true)
    end
    local row1 = K.row({
        { text = "New Game", callback = function()
            if solved and level < MAXLEVEL then level = level + 1 end
            fresh()
        end },
        { text = "Restart", callback = function()
            setPuzzle(start); updateStatus(); save(); root:refresh(true)
        end },
        { text = "Hint", callback = function()
            if solved then return end
            local sol = solve(G)
            if sol and #sol > 0 then
                hint = sol[math.random(#sol)]
                status.set("Hint: press the ringed tile")
                root:refresh()
            end
        end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    local row2 = K.row({
        { text = "Level -", callback = function()
            if level > 1 then level = level - 1; fresh() end
        end },
        { text = "Level +", callback = function()
            if level < MAXLEVEL then level = level + 1; fresh() end
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Lights Out", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_lightsout", is_doc_only = false }
