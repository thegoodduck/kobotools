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

-- ===== Conway's Game of Life =====
local COLS, ROWS = 40, 30 -- 40 columns x 30 rows (the Gosper gun is 36 wide)
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

local function fromRows(rows)
    local cells = {}
    for y, row in ipairs(rows) do
        for x = 1, #row do
            if row:sub(x, x) == "#" then cells[#cells + 1] = { x - 1, y - 1 } end
        end
    end
    return cells
end

local PRESETS = {
    glider = fromRows({ ".#.", "..#", "###" }),
    gun = { { 24, 0 }, { 22, 1 }, { 24, 1 },
        { 12, 2 }, { 13, 2 }, { 20, 2 }, { 21, 2 }, { 34, 2 }, { 35, 2 },
        { 11, 3 }, { 15, 3 }, { 20, 3 }, { 21, 3 }, { 34, 3 }, { 35, 3 },
        { 0, 4 }, { 1, 4 }, { 10, 4 }, { 16, 4 }, { 20, 4 }, { 21, 4 },
        { 0, 5 }, { 1, 5 }, { 10, 5 }, { 14, 5 }, { 16, 5 }, { 17, 5 }, { 22, 5 }, { 24, 5 },
        { 10, 6 }, { 16, 6 }, { 24, 6 },
        { 11, 7 }, { 15, 7 },
        { 12, 8 }, { 13, 8 } },
    pulsar = fromRows({
        "..###...###..", ".............", "#....#.#....#", "#....#.#....#", "#....#.#....#",
        "..###...###..", ".............", "..###...###..", "#....#.#....#", "#....#.#....#",
        "#....#.#....#", ".............", "..###...###..",
    }),
}

local function idx(x, y) return y * COLS + x + 1 end -- 0-based x,y -> 1-based index

local function blank()
    local g = {}
    for i = 1, COLS * ROWS do g[i] = 0 end
    return g
end

-- one generation; bounded grid (cells outside the board are dead)
local function stepGrid(g)
    local n = {}
    for y = 0, ROWS - 1 do
        for x = 0, COLS - 1 do
            local c = 0
            for dy = -1, 1 do
                local yy = y + dy
                if yy >= 0 and yy < ROWS then
                    for dx = -1, 1 do
                        local xx = x + dx
                        if (dx ~= 0 or dy ~= 0) and xx >= 0 and xx < COLS then
                            c = c + g[idx(xx, yy)]
                        end
                    end
                end
            end
            local alive = g[idx(x, y)] == 1
            n[idx(x, y)] = (c == 3 or (alive and c == 2)) and 1 or 0
        end
    end
    return n
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.life = function(on_close)
    math.randomseed(os.time())
    local L = K.layout(3)
    local CS = math.floor((L.W - 2 * L.side) / COLS) -- 25 px cells
    local BH = CS * ROWS
    local OX = math.floor((L.W - CS * COLS) / 2)
    local G, gen = blank(), 0
    local root
    local status = K.status(L.W, L.status, 38)

    local function population()
        local n = 0
        for i = 1, COLS * ROWS do n = n + G[i] end
        return n
    end

    local function updateStatus()
        status.set(string.format("Gen %d   Alive %d", gen, population()))
    end

    local function paint(self, bb, x, y)
        bb:paintRect(x, y, L.W, BH, WHITE)
        bb:paintRect(x + OX, y, CS * COLS, BH, Blitbuffer.COLOR_GRAY_5) -- grid lines
        for r = 0, ROWS - 1 do
            for c = 0, COLS - 1 do
                local cx, cy = x + OX + c * CS, y + r * CS
                local KK = package.loaded["ktkit"]
                if KK and G[idx(c, r)] == 1 then KK.fill(bb, cx + 1, cy + 1, CS - 2, CS - 2, KK.SEQ[(c + r) % 6 + 1])
                else bb:paintRect(cx + 1, cy + 1, CS - 2, CS - 2, G[idx(c, r)] == 1 and BLACK or WHITE) end
            end
        end
    end

    local function onTap(_, bx, by)
        local c, r = math.floor((bx - OX) / CS), math.floor(by / CS)
        if c < 0 or c >= COLS or r < 0 or r >= ROWS then return end
        local i = idx(c, r)
        G[i] = 1 - G[i]
        updateStatus()
        root:refresh()
    end

    local board = K.board(L.W, BH, paint, onTap)

    local function setGrid(g)
        G, gen = g, 0
        updateStatus()
        root:refresh(true)
    end

    local function preset(name)
        local cells = PRESETS[name]
        local w, h = 0, 0
        for _, p in ipairs(cells) do
            w = math.max(w, p[1] + 1)
            h = math.max(h, p[2] + 1)
        end
        local ox, oy = math.floor((COLS - w) / 2), math.floor((ROWS - h) / 2)
        local g = blank()
        for _, p in ipairs(cells) do g[idx(ox + p[1], oy + p[2])] = 1 end
        setGrid(g)
    end

    local function advance(n)
        for _ = 1, n do
            G = stepGrid(G)
            gen = gen + 1
        end
        updateStatus()
        root:refresh()
    end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local rowW = L.W - 2 * L.side
    local row1 = K.row({
        { text = "Step", callback = function() advance(1) end },
        { text = "Run 10", callback = function() advance(10) end },
        { text = "Run 50", callback = function() advance(50) end },
    }, rowW, L.btn, L.gap, 34)
    local row2 = K.row({
        { text = "Random", callback = function()
            local g = blank()
            for i = 1, COLS * ROWS do g[i] = math.random() < 0.3 and 1 or 0 end
            setGrid(g)
        end },
        { text = "Clear", callback = function() setGrid(blank()) end },
        { text = "Exit", callback = function() root:exit() end },
    }, rowW, L.btn, L.gap, 34)
    local row3 = K.row({
        { text = "Glider", callback = function() preset("glider") end },
        { text = "Gun", callback = function() preset("gun") end },
        { text = "Pulsar", callback = function() preset("pulsar") end },
    }, rowW, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Game of Life", status = status, board = board,
        rows = { indent(row1), indent(row2), indent(row3) }, on_close = on_close,
    })
    UIManager:show(root)
    preset("glider")
end

return WidgetContainer:extend{ name = "kt_life", is_doc_only = false }
