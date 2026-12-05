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

-- ===== Connect 4 =====
local COLS, ROWS = 7, 6
local ORDER = { 4, 3, 5, 2, 6, 1, 7 } -- centre first for better pruning
local WIN_SCORE = 100000

-- cell index: (col-1)*ROWS + row, row 1 = bottom
local function idx(c, r) return (c - 1) * ROWS + r end

-- all 4-in-a-row windows
local WINDOWS = {}
do
    local dirs = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }
    for c = 1, COLS do
        for r = 1, ROWS do
            for _, d in ipairs(dirs) do
                local ec, er = c + 3 * d[1], r + 3 * d[2]
                if ec >= 1 and ec <= COLS and er >= 1 and er <= ROWS then
                    local w = {}
                    for k = 0, 3 do w[#w + 1] = idx(c + k * d[1], r + k * d[2]) end
                    WINDOWS[#WINDOWS + 1] = w
                end
            end
        end
    end
end

-- returns list of the 4 winning cells if the piece at (c, r) completes a line
local function winAt(b, c, r)
    local p = b[idx(c, r)]
    for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }) do
        local cells = { idx(c, r) }
        for s = -1, 1, 2 do
            local cc, rr = c + s * d[1], r + s * d[2]
            while cc >= 1 and cc <= COLS and rr >= 1 and rr <= ROWS and b[idx(cc, rr)] == p do
                cells[#cells + 1] = idx(cc, rr)
                cc, rr = cc + s * d[1], rr + s * d[2]
            end
        end
        if #cells >= 4 then return cells end
    end
    return nil
end

local function winsNow(b, c, r)
    local p = b[idx(c, r)]
    for d = 1, 4 do
        local dc, dr
        if d == 1 then dc, dr = 1, 0 elseif d == 2 then dc, dr = 0, 1
        elseif d == 3 then dc, dr = 1, 1 else dc, dr = 1, -1 end
        local n = 1
        local cc, rr = c + dc, r + dr
        while cc >= 1 and cc <= COLS and rr >= 1 and rr <= ROWS and b[(cc - 1) * ROWS + rr] == p do
            n = n + 1; cc = cc + dc; rr = rr + dr
        end
        cc, rr = c - dc, r - dr
        while cc >= 1 and cc <= COLS and rr >= 1 and rr <= ROWS and b[(cc - 1) * ROWS + rr] == p do
            n = n + 1; cc = cc - dc; rr = rr - dr
        end
        if n >= 4 then return true end
    end
    return false
end

-- static evaluation from the point of view of `me`
local function evaluate(b, me)
    local opp = 3 - me
    local score = 0
    for c = 1, COLS do
        local w = 4 - math.abs(c - 4) -- centre column bonus
        for r = 1, ROWS do
            local v = b[(c - 1) * ROWS + r]
            if v == me then score = score + w elseif v == opp then score = score - w end
        end
    end
    for i = 1, #WINDOWS do
        local w = WINDOWS[i]
        local m, o = 0, 0
        for k = 1, 4 do
            local v = b[w[k]]
            if v == me then m = m + 1 elseif v == opp then o = o + 1 end
        end
        if o == 0 then
            if m == 3 then score = score + 50 elseif m == 2 then score = score + 8 end
        elseif m == 0 then
            if o == 3 then score = score - 60 elseif o == 2 then score = score - 8 end
        end
    end
    return score
end

-- Alpha-beta AI with iterative deepening and a CPU-time budget.
-- b: cell array, h: column heights. Returns column, depth reached.
local function aiPick(b, h, me, max_depth, budget)
    local clock = os.clock
    local deadline = clock() + budget
    local nodes, aborted = 0, false
    local nmoves = 0
    for c = 1, COLS do nmoves = nmoves + h[c] end

    local function search(side, depth, alpha, beta, ply)
        nodes = nodes + 1
        if nodes % 200 == 0 and clock() > deadline then aborted = true end
        if aborted then return 0 end
        if nmoves >= COLS * ROWS then return 0 end
        if depth == 0 then return evaluate(b, side) end
        local best = -1e9
        for oi = 1, COLS do
            local c = ORDER[oi]
            local r = h[c] + 1
            if r <= ROWS then
                b[(c - 1) * ROWS + r] = side
                h[c] = r
                nmoves = nmoves + 1
                local s
                if winsNow(b, c, r) then s = WIN_SCORE - ply
                else s = -search(3 - side, depth - 1, -beta, -alpha, ply + 1) end
                nmoves = nmoves - 1
                h[c] = r - 1
                b[(c - 1) * ROWS + r] = 0
                if aborted then return 0 end
                if s > best then best = s end
                if best > alpha then alpha = best end
                if alpha >= beta then break end
            end
        end
        return best
    end

    -- legal moves, centre first
    local moves = {}
    for oi = 1, COLS do
        local c = ORDER[oi]
        if h[c] < ROWS then moves[#moves + 1] = c end
    end
    if #moves == 0 then return nil, 0 end
    local best_move, reached = moves[1], 0
    for depth = 1, max_depth do
        local cur_best, cur_move = -1e9, nil
        local alpha = -1e9
        for _, c in ipairs(moves) do
            local r = h[c] + 1
            b[(c - 1) * ROWS + r] = me
            h[c] = r
            nmoves = nmoves + 1
            local s
            if winsNow(b, c, r) then s = WIN_SCORE
            else s = -search(3 - me, depth - 1, -1e9, -alpha, 1) end
            nmoves = nmoves - 1
            h[c] = r - 1
            b[(c - 1) * ROWS + r] = 0
            if aborted then break end
            if s > cur_best then cur_best, cur_move = s, c end
            if cur_best > alpha then alpha = cur_best end
        end
        if aborted then break end
        best_move, reached = cur_move, depth
        -- search the previous best move first next iteration
        for i, c in ipairs(moves) do
            if c == best_move then table.remove(moves, i); table.insert(moves, 1, c); break end
        end
        if cur_best >= WIN_SCORE - 50 then break end -- forced win found
    end
    return best_move, reached
end

local LEVELS = {
    { name = "Easy", depth = 2, random = 0.3 },
    { name = "Normal", depth = 5, random = 0 },
    { name = "Hard", depth = 8, random = 0 },
}

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.connect4 = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("connect4")
    local vs_ai, human_first, level = true, true, 3
    local p1_first = true
    local tally = { ai = { 0, 0, 0 }, p2 = { 0, 0, 0 } }
    if st then
        local v = st:readSetting("vs_ai"); if v ~= nil then vs_ai = v end
        v = st:readSetting("human_first"); if v ~= nil then human_first = v end
        v = st:readSetting("p1_first"); if v ~= nil then p1_first = v end
        v = st:readSetting("level"); if LEVELS[v or 0] then level = v end
        v = st:readSetting("tally"); if type(v) == "table" and v.ai and v.p2 then tally = v end
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("vs_ai", vs_ai)
            st:saveSetting("human_first", human_first)
            st:saveSetting("p1_first", p1_first)
            st:saveSetting("level", level)
            st:saveSetting("tally", tally)
            st:flush()
        end)
    end

    local B, H, turn, over, wcells, result, last, busy, info
    local hist = {}
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 40)
    local root, btn_mode, btn_start, btn_level

    local function firstMark()
        if vs_ai then return human_first and 1 or 2 end
        return p1_first and 1 or 2
    end

    -- the game in progress survives closing the app (state.lua "game"; the launcher shows "Continue")
    local function saveGame()
        if not st or busy then return end
        pcall(function()
            if over or not B then st:delSetting("game")
            else st:saveSetting("game", { B = B, H = H, turn = turn, last = last, vs = vs_ai }) end
            st:flush()
        end)
    end
    local function restoreGame()
        local g = st and st:readSetting("game")
        if type(g) ~= "table" or type(g.B) ~= "table" or type(g.H) ~= "table" or #g.B ~= COLS * ROWS or #g.H ~= COLS
            or g.vs ~= vs_ai or (g.turn ~= 1 and g.turn ~= 2) then return false end
        B, H, turn, last = g.B, g.H, g.turn, g.last
        over, wcells, result, info, busy, hist = false, nil, nil, nil, false, {}
        return true
    end

    local function updateStatus()
        saveGame()
        local t
        if over then
            if result == 0 then t = "Draw!"
            elseif vs_ai then t = (result == 1) and "You win!" or "AI wins!"
            else t = (result == 1 and "Black" or "White") .. " wins!" end
        elseif vs_ai then
            if turn == 1 then t = (info or "") .. "Your turn" else t = "AI thinking..." end
        else
            t = (turn == 1 and "Black" or "White") .. "'s turn"
        end
        status.set(t)
    end

    local function place(c)
        local r = H[c] + 1
        B[idx(c, r)] = turn
        H[c] = r
        last = idx(c, r)
        local w = winAt(B, c, r)
        local full = true
        for k = 1, COLS do if H[k] < ROWS then full = false end end
        if w then
            over, wcells, result = true, w, turn
        elseif full then
            over, result = true, 0
        end
        if over then
            local t = vs_ai and tally.ai or tally.p2
            if result == 0 then t[3] = t[3] + 1 else t[result] = t[result] + 1 end
            save()
        else
            turn = 3 - turn
        end
    end

    local function aiTurn()
        local lv = LEVELS[level]
        local col
        if lv.random > 0 and math.random() < lv.random then
            local opts = {}
            for c = 1, COLS do if H[c] < ROWS then opts[#opts + 1] = c end end
            col = opts[math.random(#opts)]
        else
            col = aiPick(B, H, 2, lv.depth, 0.65)
        end
        place(col)
        info = "AI played column " .. col .. ".  "
        busy = false
        updateStatus()
        root:refresh(over)
    end

    local function newGame()
        hist = {}
        B = {}
        for i = 1, COLS * ROWS do B[i] = 0 end
        H = {}
        for c = 1, COLS do H[c] = 0 end
        turn, over, wcells, result, last, info = firstMark(), false, nil, nil, nil, nil
        busy = false
        updateStatus()
        if vs_ai and turn == 2 then
            busy = true
            UIManager:scheduleIn(0.2, aiTurn)
        end
    end

    local function geom()
        local cell = math.floor(L.board / COLS)
        return cell, math.floor((L.board - cell * COLS) / 2)
    end

    local function paint(self, bb, x, y)
        local cell, ox = geom()
        local gx, gy = x + ox, y
        local gw, gh = cell * COLS, cell * ROWS
        local KK = package.loaded["ktkit"]
        if KK then KK.fill(bb, gx, gy, gw, gh, KK.C.blue) else bb:paintRect(gx, gy, gw, gh, Blitbuffer.COLOR_GRAY_B) end
        bb:paintBorder(gx, gy, gw, gh, 6, BLACK)
        local rad = math.floor(cell * 0.40)
        local ring = math.floor(10 * L.u)
        local win = {}
        if wcells then for _, i in ipairs(wcells) do win[i] = true end end
        for c = 1, COLS do
            for r = 1, ROWS do
                local cx = gx + (c - 1) * cell + math.floor(cell / 2)
                local cy = gy + (ROWS - r) * cell + math.floor(cell / 2)
                local v = B[idx(c, r)]
                if v == 0 then
                    bb:paintCircle(cx, cy, rad, WHITE)
                    bb:paintCircle(cx, cy, rad, Blitbuffer.COLOR_GRAY_5, 3)
                elseif v == 1 then
                    if KK then KK.circle(bb, cx, cy, rad, BLACK); KK.circle(bb, cx, cy, rad - 4, KK.C.red) else bb:paintCircle(cx, cy, rad, BLACK) end
                    if win[idx(c, r)] then bb:paintCircle(cx, cy, math.floor(rad * 0.55), WHITE, math.floor(8 * L.u)) end
                    if last == idx(c, r) and not wcells then bb:paintCircle(cx, cy, math.floor(rad * 0.22), WHITE) end
                else
                    if KK then KK.circle(bb, cx, cy, rad, BLACK); KK.circle(bb, cx, cy, rad - 4, KK.C.yellow)
                    else bb:paintCircle(cx, cy, rad, WHITE); bb:paintCircle(cx, cy, rad, BLACK, ring) end
                    if win[idx(c, r)] then bb:paintCircle(cx, cy, math.floor(rad * 0.55), BLACK, math.floor(8 * L.u)) end
                    if last == idx(c, r) and not wcells then bb:paintCircle(cx, cy, math.floor(rad * 0.22), BLACK) end
                end
            end
        end
        local line
        if vs_ai then
            line = string.format("You %d    AI %d    Draws %d", tally.ai[1], tally.ai[2], tally.ai[3])
        else
            line = string.format("Black %d    White %d    Draws %d", tally.p2[1], tally.p2[2], tally.p2[3])
        end
        K.drawText(bb, line, math.floor(34 * L.u), x, gy + gh + 4, L.board, L.board - gh - 4, false, false)
    end

    local function onTap(_, bx, by)
        if over or busy then return end
        if vs_ai and turn ~= 1 then return end
        local cell, ox = geom()
        local c = math.floor((bx - ox) / cell) + 1
        if bx < ox or c < 1 or c > COLS or by > cell * ROWS then return end
        if H[c] >= ROWS then return end
        -- take back: the position before this move (and the AI's reply)
        local cb, ch = {}, {}
        for i = 1, #B do cb[i] = B[i] end
        for i = 1, #H do ch[i] = H[i] end
        hist[#hist + 1] = { B = cb, H = ch, turn = turn, last = last }
        place(c)
        info = nil
        if vs_ai and not over then
            busy = true
            status.set("AI thinking...")
            root:refresh()
            UIManager:scheduleIn(0.15, aiTurn)
            return
        end
        updateStatus()
        root:refresh(over)
    end

    local board = K.board(L.board, L.board, paint, onTap)

    local function modeText() return vs_ai and "vs AI" or "2 players" end
    local function startText()
        if vs_ai then return human_first and "You start" or "AI starts" end
        return p1_first and "Black starts" or "White starts"
    end
    local function levelText() return "AI: " .. LEVELS[level].name end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local row1 = K.row({
        { text = modeText(), callback = function()
            vs_ai = not vs_ai
            K.setBtn(btn_mode, modeText()); K.setBtn(btn_start, startText())
            save(); newGame(); root:refresh(true)
        end },
        { text = startText(), callback = function()
            if vs_ai then human_first = not human_first else p1_first = not p1_first end
            K.setBtn(btn_start, startText())
            save(); newGame(); root:refresh(true)
        end },
        { text = levelText(), callback = function()
            level = level % #LEVELS + 1
            K.setBtn(btn_level, levelText())
            save(); newGame(); root:refresh(true)
        end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)
    btn_mode, btn_start, btn_level = row1.buttons[1], row1.buttons[2], row1.buttons[3]
    local row2 = K.row({
        { text = "↶ Take back", callback = function()
            if busy then return end
            local h = table.remove(hist)
            if not h then status.set("Nothing to take back"); return root:refresh() end
            B, H, turn, last = h.B, h.H, h.turn, h.last
            over, wcells, result, info = false, nil, nil, nil
            updateStatus(); root:refresh()
        end },
        { text = "New Game", callback = function() newGame(); root:refresh(true) end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)

    root = K.root(L, {
        title = "Connect 4", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    if restoreGame() then
        updateStatus()
        if vs_ai and turn == 2 then busy = true; UIManager:scheduleIn(0.5, aiTurn) end
    else
        newGame()
    end
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_connect4", is_doc_only = false }
