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

-- ===== Maze =====
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local SIZES = { S = { 10, 14 }, M = { 14, 20 }, L = { 20, 30 }, Lv = { 5, 7 } } -- cells wide x tall
local DIRS = { "N", "E", "S", "W" }
local DELTA = { N = { 0, -1 }, E = { 1, 0 }, S = { 0, 1 }, W = { -1, 0 } }
local OPP = { N = "S", E = "W", S = "N", W = "E" }

-- Recursive backtracker, written iteratively so the Lua stack stays shallow.
-- walls[i][dir] = true when the wall on that side of cell i is still standing.
local function generate(cw, ch)
    local walls, seen = {}, {}
    for y = 1, ch do
        for x = 1, cw do
            walls[(y - 1) * cw + x] = { N = true, E = true, S = true, W = true }
        end
    end
    local stack = { { 1, 1 } }
    seen[1] = true
    while #stack > 0 do
        local x, y = stack[#stack][1], stack[#stack][2]
        local opts = {}
        for _, d in ipairs(DIRS) do
            local nx, ny = x + DELTA[d][1], y + DELTA[d][2]
            if nx >= 1 and nx <= cw and ny >= 1 and ny <= ch and not seen[(ny - 1) * cw + nx] then
                opts[#opts + 1] = d
            end
        end
        if #opts == 0 then
            stack[#stack] = nil
        else
            local d = opts[math.random(#opts)]
            local nx, ny = x + DELTA[d][1], y + DELTA[d][2]
            walls[(y - 1) * cw + x][d] = false
            walls[(ny - 1) * cw + nx][OPP[d]] = false
            seen[(ny - 1) * cw + nx] = true
            stack[#stack + 1] = { nx, ny }
        end
    end
    return walls
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.maze = function(on_close)
    math.randomseed(os.time())
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local maxW, maxH = L.W - 2 * L.side, L.board
    local root, sizeRow
    local sz = "M"
    local mst = K.settings("maze")
    local level = (mst and mst:readSetting("level")) or 1
    local cw, ch, CS, OX, OY
    local walls, px, py, moves, path, won

    local function idx(x, y) return (y - 1) * cw + x end

    local function updateStatus()
        if won then
            status.set(sz == "Lv" and string.format("Level %d cleared in %d moves! Tap New for level %d", level - 1, moves, level)
                or string.format("Solved in %d moves! Tap New for another", moves))
        elseif path then
            status.set(string.format("Size %s   Moves %d   Shortest %d", sz, moves, #path - 1))
        else
            status.set(sz == "Lv" and string.format("Level %d   Moves %d", level, moves) or string.format("Size %s   Moves %d", sz, moves))
        end
    end

    local function markSize()
        for i, name in ipairs({ "Lv", "M", "L" }) do
            K.setBtn(sizeRow.buttons[i], name, name == sz)
        end
    end

    local function newMaze()
        if sz == "Lv" then
            -- level mode: the maze grows by one cell each level, up to the L size
            cw, ch = math.min(20, 4 + level), math.min(30, 6 + math.floor(level * 1.5))
        else
            cw, ch = SIZES[sz][1], SIZES[sz][2]
        end
        walls = generate(cw, ch)
        CS = math.min(math.floor(maxW / cw), math.floor(maxH / ch))
        OX = math.floor((L.W - cw * CS) / 2)
        OY = math.floor((L.board - ch * CS) / 2)
        px, py, moves, path, won = 1, 1, 0, nil, false
        updateStatus()
        markSize()
    end

    local function paint(self, bb, x, y)
        bb:paintRect(x, y, L.W, L.board, WHITE)
        local t = math.max(3, math.floor(CS / 10)) -- wall thickness
        local ox, oy = x + OX, y + OY
        local function center(cx, cy)
            return ox + (cx - 1) * CS + math.floor(CS / 2), oy + (cy - 1) * CS + math.floor(CS / 2)
        end
        -- goal (bottom-right)
        local KK = package.loaded["ktkit"]
        if KK then KK.fill(bb, ox + (cw - 1) * CS + t, oy + (ch - 1) * CS + t, CS - 2 * t, CS - 2 * t, KK.C.green)
        else bb:paintRect(ox + (cw - 1) * CS + t, oy + (ch - 1) * CS + t, CS - 2 * t, CS - 2 * t, Blitbuffer.COLOR_GRAY_9) end
        -- solver path
        if path then
            local dot = math.max(4, math.floor(CS / 5))
            local lastx, lasty
            for _, i in ipairs(path) do
                local cx, cy = (i - 1) % cw + 1, math.floor((i - 1) / cw) + 1
                local mx, my = center(cx, cy)
                if lastx then
                    if KK then KK.line(bb, lastx, lasty, mx, my, math.max(4, math.floor(CS / 6)), KK.C.orange)
                    else K.line(bb, lastx, lasty, mx, my, math.max(4, math.floor(CS / 6)), Blitbuffer.COLOR_GRAY_7) end
                end
                lastx, lasty = mx, my
                bb:paintRect(mx - math.floor(dot / 2), my - math.floor(dot / 2), dot, dot, BLACK)
            end
        end
        -- walls
        for cy = 1, ch do
            for cx = 1, cw do
                local w = walls[idx(cx, cy)]
                local x0, y0 = ox + (cx - 1) * CS, oy + (cy - 1) * CS
                if w.N then bb:paintRect(x0, y0, CS, t, BLACK) end
                if w.W then bb:paintRect(x0, y0, t, CS, BLACK) end
                if cy == ch and w.S then bb:paintRect(x0, y0 + CS - t, CS, t, BLACK) end
                if cx == cw and w.E then bb:paintRect(x0 + CS - t, y0, t, CS, BLACK) end
            end
        end
        -- player
        local pcx, pcy = center(px, py)
        if KK then KK.circle(bb, pcx, pcy, math.max(4, math.floor(CS * 0.3)), KK.C.red)
        else bb:paintCircle(pcx, pcy, math.max(4, math.floor(CS * 0.3)), BLACK) end
    end

    local function move(dir)
        if won then return end
        if walls[idx(px, py)][dir] then return end
        local v = DELTA[dir]
        px, py = px + v[1], py + v[2]
        moves = moves + 1
        path = nil
        if px == cw and py == ch then
            won = true
            if sz == "Lv" then
                level = level + 1
                if mst then pcall(function() mst:saveSetting("level", level); mst:flush() end) end
            end
        end
        updateStatus()
        root:refresh()
    end

    local function onTap(_, bx, by)
        local cx = math.floor((bx - OX) / CS) + 1
        local cy = math.floor((by - OY) / CS) + 1
        if cx < 1 or cx > cw or cy < 1 or cy > ch then return end
        local dx, dy = cx - px, cy - py
        if dx == 1 and dy == 0 then move("E")
        elseif dx == -1 and dy == 0 then move("W")
        elseif dx == 0 and dy == 1 then move("S")
        elseif dx == 0 and dy == -1 then move("N") end
    end

    -- breadth-first search from the player to the goal; path = list of cell indices
    local function solve()
        local start, goal = idx(px, py), idx(cw, ch)
        local prev = { [start] = 0 }
        local queue, head = { start }, 1
        while head <= #queue do
            local cur = queue[head]
            head = head + 1
            if cur == goal then break end
            local x, y = (cur - 1) % cw + 1, math.floor((cur - 1) / cw) + 1
            for _, d in ipairs(DIRS) do
                if not walls[cur][d] then
                    local nx, ny = x + DELTA[d][1], y + DELTA[d][2]
                    if nx >= 1 and nx <= cw and ny >= 1 and ny <= ch then
                        local ni = idx(nx, ny)
                        if prev[ni] == nil then
                            prev[ni] = cur
                            queue[#queue + 1] = ni
                        end
                    end
                end
            end
        end
        if prev[goal] == nil then return end
        local list, cur = {}, goal
        while cur ~= 0 do
            table.insert(list, 1, cur)
            cur = prev[cur]
        end
        path = list
        updateStatus()
        root:refresh()
    end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local rowW = L.W - 2 * L.side
    local board = K.board(L.W, L.board, paint, onTap)
    local arrows = K.row({
        { text = "Left", callback = function() move("W") end },
        { text = "Up", callback = function() move("N") end },
        { text = "Down", callback = function() move("S") end },
        { text = "Right", callback = function() move("E") end },
    }, rowW, L.btn, L.gap, 34)
    local function setSize(name)
        return function()
            sz = name
            newMaze()
            root:refresh(true)
        end
    end
    sizeRow = K.row({
        { text = "Lv", callback = setSize("Lv") },
        { text = "M", callback = setSize("M") },
        { text = "L", callback = setSize("L") },
        { text = "New", callback = function() newMaze(); root:refresh(true) end },
        { text = "Solve", callback = function()
            if not won then solve() end
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, rowW, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Maze", status = status, board = board,
        rows = { indent(arrows), indent(sizeRow) }, on_close = on_close,
    })
    newMaze()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_maze", is_doc_only = false }
