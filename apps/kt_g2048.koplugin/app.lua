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
            background = Blitbuffer.ColorRGB32(213, 243, 243, 0xFF),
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
        background = Blitbuffer.ColorRGB32(0, 136, 136, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== 2048 =====
local GREYS = { -- by tile level (log2): fill colour, white text?
    [1] = { Blitbuffer.COLOR_GRAY_E, false }, [2] = { Blitbuffer.COLOR_GRAY_D, false },
    [3] = { Blitbuffer.COLOR_LIGHT_GRAY, false }, [4] = { Blitbuffer.COLOR_GRAY_B, false },
    [5] = { Blitbuffer.COLOR_GRAY_9, false }, [6] = { Blitbuffer.COLOR_GRAY_7, true },
    [7] = { Blitbuffer.COLOR_GRAY_5, true }, [8] = { Blitbuffer.COLOR_GRAY_4, true },
    [9] = { Blitbuffer.COLOR_GRAY_3, true }, [10] = { Blitbuffer.COLOR_GRAY_2, true },
    [11] = { Blitbuffer.COLOR_BLACK, true },
}

-- ENGINE START
local N = 4
local function lineIndices(dir)
    local L = {}
    for i = 0, N - 1 do
        local l = {}
        for j = 0, N - 1 do
            local r, c
            if dir == "west" then r, c = i, j
            elseif dir == "east" then r, c = i, N - 1 - j
            elseif dir == "north" then r, c = j, i
            else r, c = N - 1 - j, i end
            l[#l + 1] = r * N + c + 1
        end
        L[#L + 1] = l
    end
    return L
end
local LINES = {}
for _, d in ipairs({ "west", "east", "north", "south" }) do LINES[d] = lineIndices(d) end

local function copyGrid(g)
    local c = {}
    for i = 1, N * N do c[i] = g[i] end
    return c
end

-- returns new grid, gained score, moved?
local function slide(grid, dir)
    local g = copyGrid(grid)
    local gained, moved = 0, false
    for _, idx in ipairs(LINES[dir]) do
        local vals = {}
        for _, i in ipairs(idx) do if g[i] ~= 0 then vals[#vals + 1] = g[i] end end
        local out, k = {}, 1
        while k <= #vals do
            if vals[k + 1] and vals[k + 1] == vals[k] then
                out[#out + 1] = vals[k] * 2
                gained = gained + vals[k] * 2
                k = k + 2
            else
                out[#out + 1] = vals[k]
                k = k + 1
            end
        end
        for j, i in ipairs(idx) do
            local v = out[j] or 0
            if g[i] ~= v then moved = true end
            g[i] = v
        end
    end
    return g, gained, moved
end

local function canMove(g)
    for i = 1, N * N do
        if g[i] == 0 then return true end
    end
    for _, d in ipairs({ "west", "north" }) do
        local _, _, moved = slide(g, d)
        if moved then return true end
    end
    return false
end

local function spawn(g)
    local empty = {}
    for i = 1, N * N do if g[i] == 0 then empty[#empty + 1] = i end end
    if #empty == 0 then return end
    g[empty[math.random(#empty)]] = (math.random() < 0.9) and 2 or 4
end

local function maxTile(g)
    local m = 0
    for i = 1, N * N do if g[i] > m then m = g[i] end end
    return m
end

-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("g2048")
    local S = { grid = {}, score = 0, best = 0, over = false, won = false }
    local function load()
        if not st then return end
        local g = st:readSetting("grid")
        if type(g) == "table" and #g == N * N then
            S.grid = g
            S.score = st:readSetting("score") or 0
            S.over = st:readSetting("over") or false
            S.won = st:readSetting("won") or false
            local pg = st:readSetting("prev_grid")
            if type(pg) == "table" and #pg == N * N then
                S.prev = { grid = pg, score = st:readSetting("prev_score") or 0 }
            end
        end
        S.best = st:readSetting("best") or 0
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("grid", S.grid)
            st:saveSetting("score", S.score)
            st:saveSetting("best", S.best)
            st:saveSetting("over", S.over)
            st:saveSetting("won", S.won)
            st:saveSetting("prev_grid", S.prev and S.prev.grid or nil)
            st:saveSetting("prev_score", S.prev and S.prev.score or nil)
            st:flush()
        end)
    end
    local function newGame()
        S.grid = {}
        for i = 1, N * N do S.grid[i] = 0 end
        S.score, S.over, S.won, S.prev = 0, false, false, nil
        spawn(S.grid); spawn(S.grid)
    end
    load()
    if #S.grid ~= N * N then newGame() end

    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local root
    local function updateStatus()
        local t = string.format("Score %d     Best %d", S.score, S.best)
        if S.over then t = "GAME OVER   " .. t
        elseif S.won then t = "2048!  keep going   " .. t end
        status.set(t)
    end

    local function paint(self, bb, x, y)
        local size = L.board
        local frame = math.floor(8 * L.u)
        local gap = math.floor(14 * L.u)
        bb:paintRect(x, y, size, size, BLACK)
        local cell = math.floor((size - 2 * frame - (N - 1) * gap) / N)
        for r = 0, N - 1 do
            for c = 0, N - 1 do
                local cx = x + frame + c * (cell + gap)
                local cy = y + frame + r * (cell + gap)
                local v = S.grid[r * N + c + 1]
                if v == 0 then
                    bb:paintRect(cx, cy, cell, cell, Blitbuffer.COLOR_WHITE)
                    bb:paintRect(cx + 4, cy + 4, cell - 8, cell - 8, Blitbuffer.COLOR_GRAY_E)
                else
                    local lvl = math.min(11, math.floor(math.log(v) / math.log(2) + 0.5))
                    local sty = GREYS[lvl]
                    local KK = package.loaded["ktkit"]
                    local TC = KK and { KK.C.lyellow, KK.C.lorange, KK.C.orange, KK.C.red, KK.C.pink, KK.C.purple, KK.C.blue, KK.C.teal, KK.C.green, KK.C.lime, KK.C.navy }
                    if TC then KK.fill(bb, cx, cy, cell, cell, TC[lvl]) else bb:paintRect(cx, cy, cell, cell, sty[1]) end
                    bb:paintBorder(cx, cy, cell, cell, 3, BLACK)
                    local digits = #tostring(v)
                    local px = digits <= 2 and 84 or (digits == 3 and 70 or 54)
                    px = math.floor(px * L.u)
                    K.drawText(bb, tostring(v), px, cx, cy, cell, cell, lvl >= 3, true)
                end
            end
        end
    end

    local function doMove(dir)
        if S.over then return end
        local g, gained, moved = slide(S.grid, dir)
        if not moved then
            status.set("Can't move that way")
            root:refresh()
            return
        end
        S.prev = { grid = S.grid, score = S.score }
        S.grid = g
        S.score = S.score + gained
        if S.score > S.best then S.best = S.score end
        spawn(S.grid)
        if not S.won and maxTile(S.grid) >= 2048 then S.won = true end
        if not canMove(S.grid) then S.over = true end
        updateStatus()
        save()
        root:refresh(S.over)
    end

    local board = K.board(L.board, L.board, paint)
    local dirs = { west = "←", north = "↑", south = "↓", east = "→" }
    local function arrow(d) return { text = dirs[d], callback = function() doMove(d) end } end
    local row1 = K.row({ arrow("west"), arrow("north"), arrow("south"), arrow("east") }, L.W - 2 * L.side, L.btn, L.gap, 52)
    local row2 = K.row({
        { text = "New Game", callback = function()
            newGame(); updateStatus(); save(); root:refresh(true)
        end },
        -- takes back the last move, once (also the move that ended the game)
        { text = "Undo", callback = function()
            if S.prev then
                local wasOver = S.over
                S.grid, S.score, S.prev = S.prev.grid, S.prev.score, nil
                S.over = not canMove(S.grid)
                updateStatus(); save(); root:refresh(wasOver)
            end
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)
    -- indent rows by the side margin
    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    root = K.root(L, {
        title = "2048", status = status, board = board,
        rows = { indent(row1), indent(row2) },
        on_close = on_close,
        on_swipe = function(d)
            if dirs[d] then doMove(d) end
        end,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
