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
            background = Blitbuffer.ColorRGB32(255, 235, 208, 0xFF),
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
        background = Blitbuffer.ColorRGB32(224, 112, 0, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Gomoku =====
local N = 15
local DIRS = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }
local GRAY_9, GRAY_D = Blitbuffer.COLOR_GRAY_9, Blitbuffer.COLOR_GRAY_D

-- pattern scores for a 9-cell line string centred on the candidate (index 5), x = mover's stones
local PATS = {
    { "xxxxx", 100000 },
    { ".xxxx.", 10000 },
    { "xxxx.", 1500 }, { ".xxxx", 1500 }, { "x.xxx", 1500 }, { "xxx.x", 1500 }, { "xx.xx", 1500 },
    { ".xxx.", 800 }, { ".xx.x.", 500 }, { ".x.xx.", 500 },
    { "xxx..", 60 }, { "..xxx", 60 }, { "xx.x.", 60 }, { ".x.xx", 60 }, { "x.xx.", 60 }, { ".xx.x", 60 },
    { ".xx.", 40 }, { ".x.x.", 30 }, { "xx...", 8 }, { "...xx", 8 }, { "x..x", 5 },
}

local function lineScore(s)
    local best, total = 0, 0
    for _, p in ipairs(PATS) do
        local pat, sc = p[1], p[2]
        local init = 1
        while true do
            local a, b = string.find(s, pat, init, true)
            if not a then break end
            if a <= 5 and b >= 5 then total = total + sc; break end
            init = a + 1
        end
    end
    return total
end

-- score for `me` playing at (x, y): me's own pattern value + (opp's value if opp played there)
local function evalCell(b, x, y, me)
    local total = 0
    for _, d in ipairs(DIRS) do
        local chars = {}
        for k = -4, 4 do
            local nx, ny = x + d[1] * k, y + d[2] * k
            local ch
            if k == 0 then ch = "x"
            elseif nx < 1 or nx > N or ny < 1 or ny > N then ch = "o"
            else
                local v = b[(ny - 1) * N + nx]
                ch = v == 0 and "." or (v == me and "x" or "o")
            end
            chars[#chars + 1] = ch
        end
        total = total + lineScore(table.concat(chars))
    end
    return total
end

local function chooseMove(b, me, nstones)
    local opp = 3 - me
    if nstones == 0 then return 8, 8 end
    local near = {}
    local minx, maxx, miny, maxy = N, 1, N, 1
    for y = 1, N do for x = 1, N do
        if b[(y - 1) * N + x] ~= 0 then
            minx, maxx = math.min(minx, x), math.max(maxx, x)
            miny, maxy = math.min(miny, y), math.max(maxy, y)
        end
    end end
    for y = 1, N do for x = 1, N do
        if b[(y - 1) * N + x] ~= 0 then
            for dy = -2, 2 do for dx = -2, 2 do
                local nx, ny = x + dx, y + dy
                if nx >= 1 and nx <= N and ny >= 1 and ny <= N and b[(ny - 1) * N + nx] == 0 then
                    near[(ny - 1) * N + nx] = true
                end
            end end
        end
    end end
    local bestS, bx, by, cnt = -1, 8, 8, 0
    for idx in pairs(near) do
        local x, y = (idx - 1) % N + 1, math.floor((idx - 1) / N) + 1
        local att = evalCell(b, x, y, me)
        local def = evalCell(b, x, y, opp)
        local cx, cy = math.abs(x - 8), math.abs(y - 8)
        local s = att * 1.05 + def + (14 - cx - cy) * 0.1
        if s > bestS + 0.5 then
            bestS, bx, by, cnt = s, x, y, 1
        elseif s > bestS - 0.5 then
            cnt = cnt + 1
            if math.random(cnt) == 1 then bx, by = x, y end
        end
    end
    return bx, by
end

-- returns list of winning cell indices (>= 5 in a row through last move) or nil
local function winLine(b, x, y)
    local me = b[(y - 1) * N + x]
    if me == 0 then return nil end
    for _, d in ipairs(DIRS) do
        local cells = { (y - 1) * N + x }
        for sgn = -1, 1, 2 do
            local k = 1
            while true do
                local nx, ny = x + d[1] * k * sgn, y + d[2] * k * sgn
                if nx < 1 or nx > N or ny < 1 or ny > N or b[(ny - 1) * N + nx] ~= me then break end
                cells[#cells + 1] = (ny - 1) * N + nx
                k = k + 1
            end
        end
        if #cells >= 5 then return cells end
    end
    return nil
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gomoku = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("gomoku")
    local L = K.layout(1)
    local status = K.status(L.W, L.status, 36)
    local root, btn_side
    local b, moves = {}, {}
    local human = 1          -- 1 = black (moves first), 2 = white
    local over, winner, win = false, nil, nil
    local stats = { won = 0, lost = 0, drawn = 0 }
    local busy = false
    local msg

    for i = 1, N * N do b[i] = 0 end
    if st then
        local v = st:readSetting("human"); if v == 1 or v == 2 then human = v end
        v = st:readSetting("stats"); if type(v) == "table" then stats = v end
        v = st:readSetting("moves")
        if type(v) == "table" then
            for _, m in ipairs(v) do
                if type(m) == "number" and m >= 1 and m <= N * N and b[m] == 0 then
                    b[m] = (#moves % 2 == 0) and 1 or 2
                    moves[#moves + 1] = m
                end
            end
        end
    end
    stats.won, stats.lost, stats.drawn = stats.won or 0, stats.lost or 0, stats.drawn or 0

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("human", human)
            st:saveSetting("stats", stats)
            st:saveSetting("moves", moves)
            st:flush()
        end)
    end
    local function turn() return (#moves % 2 == 0) and 1 or 2 end

    local function checkEnd()
        local last = moves[#moves]
        if not last then return end
        local x, y = (last - 1) % N + 1, math.floor((last - 1) / N) + 1
        local w = winLine(b, x, y)
        if w then
            over, winner, win = true, b[last], w
            if winner == human then stats.won = stats.won + 1 else stats.lost = stats.lost + 1 end
        elseif #moves >= N * N then
            over, winner = true, 0
            stats.drawn = stats.drawn + 1
        end
    end

    local function statusText()
        if msg then return msg end
        if over then
            if winner == 0 then return "Draw - the board is full" end
            return winner == human and "You win!" or "The computer wins"
        end
        if busy then return "Thinking..." end
        return string.format("You are %s - your move   W%d L%d D%d",
            human == 1 and "black" or "white", stats.won, stats.lost, stats.drawn)
    end
    local function refresh(full)
        status.set(statusText())
        K.setBtn(btn_side, human == 1 and "Black" or "White", false)
        root:refresh(full)
    end

    local function aiMove()
        local me = 3 - human
        local x, y = chooseMove(b, me, #moves)
        local idx = (y - 1) * N + x
        b[idx] = me
        moves[#moves + 1] = idx
        busy = false
        checkEnd()
        save()
        refresh(over or #moves % 12 == 0)
    end
    local function scheduleAI()
        busy = true
        refresh(false)
        UIManager:scheduleIn(0.15, function()
            if busy and not over then aiMove() end
        end)
    end

    local function newGame()
        for i = 1, N * N do b[i] = 0 end
        moves, over, winner, win, msg, busy = {}, false, nil, nil, nil, false
        save()
        if human == 2 then
            scheduleAI()
        else
            refresh(true)
        end
    end
    local function toggleSide()
        if busy then return end
        human = 3 - human
        newGame()
    end
    local function undo()
        if busy then return end
        if #moves == 0 or (human == 2 and #moves <= 1) then msg = "Nothing to undo" refresh(false) return end
        local m = table.remove(moves)
        b[m] = 0
        while #moves > 0 and turn() ~= human do
            m = table.remove(moves)
            b[m] = 0
        end
        if over and winner == human then stats.won = stats.won - 1
        elseif over and winner and winner ~= 0 then stats.lost = stats.lost - 1
        elseif over then stats.drawn = stats.drawn - 1 end
        over, winner, win, msg = false, nil, nil, nil
        save()
        refresh(false)
    end

    local cell = math.floor(L.board / N)
    local bsize = cell * N
    local function onTap(_, px, py)
        msg = nil
        if over or busy then refresh(false) return end
        if turn() ~= human then return end
        local x, y = math.floor(px / cell) + 1, math.floor(py / cell) + 1
        if x < 1 or x > N or y < 1 or y > N then return end
        local idx = (y - 1) * N + x
        if b[idx] ~= 0 then msg = "That point is taken" refresh(false) return end
        b[idx] = human
        moves[#moves + 1] = idx
        checkEnd()
        save()
        if over then refresh(true) else scheduleAI() end
    end

    local half = math.floor(cell / 2)
    local function paint(self, bb, bx, by)
        local ox, oy = bx + math.floor((L.board - bsize) / 2), by
        local KK = package.loaded["ktkit"]
        if KK then KK.fill(bb, ox, oy, bsize, bsize, KK.C.wood) else bb:paintRect(ox, oy, bsize, bsize, GRAY_D) end
        for i = 0, N - 1 do
            bb:paintRect(ox + half + i * cell - 1, oy + half, 3, (N - 1) * cell + 1, BLACK)
            bb:paintRect(ox + half, oy + half + i * cell - 1, (N - 1) * cell + 1, 3, BLACK)
        end
        bb:paintBorder(ox + half - 6, oy + half - 6, (N - 1) * cell + 13, (N - 1) * cell + 13, 3, BLACK, 0)
        for _, p in ipairs({ { 4, 4 }, { 4, 12 }, { 8, 8 }, { 12, 4 }, { 12, 12 } }) do
            bb:paintCircle(ox + half + (p[1] - 1) * cell, oy + half + (p[2] - 1) * cell, 7, BLACK)
        end
        local winset = {}
        if win then for _, i in ipairs(win) do winset[i] = true end end
        local r = math.floor(cell * 0.43)
        local last = moves[#moves]
        for i = 1, N * N do
            local v = b[i]
            if v ~= 0 then
                local x, y = (i - 1) % N, math.floor((i - 1) / N)
                local cx, cy = ox + half + x * cell, oy + half + y * cell
                if v == 1 then
                    bb:paintCircle(cx, cy, r, BLACK)
                else
                    bb:paintCircle(cx, cy, r, BLACK)
                    bb:paintCircle(cx, cy, r - 4, WHITE)
                end
                if winset[i] then
                    bb:paintCircle(cx, cy, math.floor(r * 0.45), v == 1 and WHITE or BLACK)
                elseif i == last then
                    local m = math.floor(r * 0.30)
                    bb:paintRect(cx - m, cy - m, 2 * m, 2 * m, v == 1 and WHITE or BLACK)
                end
            end
        end
    end
    local function onTapOff(self, px, py) onTap(self, px - math.floor((L.board - bsize) / 2), py) end

    local board = K.board(L.board, L.board, paint, onTapOff)
    local row = K.row({
        { text = "New", callback = newGame },
        { text = "Undo", callback = undo },
        { text = human == 1 and "Black" or "White", callback = toggleSide },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    btn_side = row.buttons[3]

    root = K.root(L, { title = "Gomoku", status = status, board = board, rows = { row }, on_close = on_close })
    status.set(statusText())
    UIManager:show(root)
    root:refresh(true)
    if not over and #moves > 0 and turn() ~= human then scheduleAI()
    elseif #moves == 0 and human == 2 then scheduleAI() end
end

return WidgetContainer:extend{ name = "kt_gomoku", is_doc_only = false }
