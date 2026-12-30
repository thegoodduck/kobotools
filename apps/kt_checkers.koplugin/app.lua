-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local unpack52 = table.unpack or unpack -- LuaJIT without 5.2 compatibility has only the global unpack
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
            background = Blitbuffer.ColorRGB32(221, 230, 255, 0xFF),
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
        background = Blitbuffer.ColorRGB32(32, 80, 208, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Checkers (English draughts) =====
-- ENGINE START
-- squares 1..64, idx = (r-1)*8 + c, r=1 top. 0 empty, 1 black man, 2 black king, 3 white man, 4 white king
local ROW, COL = {}, {}
for i = 1, 64 do ROW[i] = math.floor((i - 1) / 8) + 1; COL[i] = (i - 1) % 8 + 1 end
local function sq(r, c) return (r - 1) * 8 + c end
local function sideOf(p) return p <= 2 and 1 or 2 end
local DIRS_UP = { { -1, -1 }, { -1, 1 } }
local DIRS_DOWN = { { 1, -1 }, { 1, 1 } }
local DIRS_ALL = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
local function dirsFor(p)
    if p == 2 or p == 4 then return DIRS_ALL elseif p == 1 then return DIRS_UP else return DIRS_DOWN end
end
local WIN = 100000

local function newBoard()
    local b = {}
    for i = 1, 64 do b[i] = 0 end
    for r = 1, 8 do
        for c = 1, 8 do
            if (r + c) % 2 == 1 then
                if r <= 3 then b[sq(r, c)] = 3 elseif r >= 6 then b[sq(r, c)] = 1 end
            end
        end
    end
    return b
end

-- all legal moves for side (captures are mandatory). Move = { from, to, caps = {sq...}, path = {sq...}, cap = bool }
local function genMoves(b, side)
    local caps_out, simple = {}, {}
    for i = 1, 64 do
        local p = b[i]
        if p > 0 and sideOf(p) == side then
            local king = (p == 2 or p == 4)
            local promo = (side == 1) and 1 or 8
            local caps, path = {}, {}
            b[i] = 0 -- the mover may pass over its own start square
            local function jump(r, c, k)
                local any = false
                local ds = k and DIRS_ALL or dirsFor(p)
                for d = 1, #ds do
                    local dr, dc = ds[d][1], ds[d][2]
                    local r2, c2 = r + 2 * dr, c + 2 * dc
                    if r2 >= 1 and r2 <= 8 and c2 >= 1 and c2 <= 8 then
                        local mid = sq(r + dr, c + dc)
                        local m = b[mid]
                        if m > 0 and sideOf(m) ~= side and b[sq(r2, c2)] == 0 then
                            any = true
                            b[mid] = -m
                            caps[#caps + 1] = mid
                            path[#path + 1] = sq(r2, c2)
                            if (not k) and r2 == promo then
                                caps_out[#caps_out + 1] = { from = i, to = sq(r2, c2), caps = { unpack52(caps) }, path = { unpack52(path) }, cap = true }
                            else
                                jump(r2, c2, k)
                            end
                            caps[#caps] = nil
                            path[#path] = nil
                            b[mid] = m
                        end
                    end
                end
                if not any and #caps > 0 then
                    caps_out[#caps_out + 1] = { from = i, to = sq(r, c), caps = { unpack52(caps) }, path = { unpack52(path) }, cap = true }
                end
            end
            jump(ROW[i], COL[i], king)
            b[i] = p
            if #caps_out == 0 then
                local ds = dirsFor(p)
                for d = 1, #ds do
                    local r2, c2 = ROW[i] + ds[d][1], COL[i] + ds[d][2]
                    if r2 >= 1 and r2 <= 8 and c2 >= 1 and c2 <= 8 and b[sq(r2, c2)] == 0 then
                        simple[#simple + 1] = { from = i, to = sq(r2, c2), caps = {}, path = { sq(r2, c2) } }
                    end
                end
            end
        end
    end
    if #caps_out > 0 then return caps_out end
    return simple
end

-- make a move; returns undo info
local function make(b, mv)
    local p = b[mv.from]
    local saved = {}
    b[mv.from] = 0
    for k = 1, #mv.caps do saved[k] = b[mv.caps[k]]; b[mv.caps[k]] = 0 end
    local np = p
    if p == 1 and ROW[mv.to] == 1 then np = 2 elseif p == 3 and ROW[mv.to] == 8 then np = 4 end
    b[mv.to] = np
    return p, saved
end

local function unmake(b, mv, p, saved)
    b[mv.to] = 0
    b[mv.from] = p
    for k = 1, #mv.caps do b[mv.caps[k]] = saved[k] end
end

local function evaluate(b, me)
    local s = 0
    for i = 1, 64 do
        local p = b[i]
        if p > 0 then
            local r, c = ROW[i], COL[i]
            local v
            if p == 1 then
                v = 100 + (8 - r) * 4 + (r == 8 and 8 or 0)
            elseif p == 3 then
                v = 100 + (r - 1) * 4 + (r == 1 and 8 or 0)
            else
                v = 170
            end
            if c >= 3 and c <= 6 and r >= 3 and r <= 6 then v = v + 3 end
            if c == 1 or c == 8 then v = v - 2 end
            if sideOf(p) == me then s = s + v else s = s - v end
        end
    end
    return s
end

-- iterative-deepening negamax alpha-beta with a CPU budget; returns move, depth
local function aiPick(b, side, max_depth, budget)
    local clock = os.clock
    local deadline = clock() + budget
    local nodes, aborted = 0, false

    local function search(s, depth, alpha, beta, ply)
        nodes = nodes + 1
        if nodes % 100 == 0 and clock() > deadline then aborted = true end
        if aborted then return 0 end
        local moves = genMoves(b, s)
        if #moves == 0 then return -WIN + ply end
        if depth <= 0 and (not moves[1].cap or depth <= -6) then return evaluate(b, s) end
        local best = -1e9
        for mi = 1, #moves do
            local mv = moves[mi]
            local p, saved = make(b, mv)
            local sc = -search(3 - s, depth - 1, -beta, -alpha, ply + 1)
            unmake(b, mv, p, saved)
            if aborted then return 0 end
            if sc > best then best = sc end
            if best > alpha then alpha = best end
            if alpha >= beta then break end
        end
        return best
    end

    local moves = genMoves(b, side)
    if #moves == 0 then return nil, 0 end
    if #moves == 1 then return moves[1], 0 end
    local best_move, reached = moves[1], 0
    for depth = 1, max_depth do
        local cur_best, cur_move = -1e9, nil
        local alpha = -1e9
        for _, mv in ipairs(moves) do
            local p, saved = make(b, mv)
            local sc = -search(3 - side, depth - 1, -1e9, -alpha, 1)
            unmake(b, mv, p, saved)
            if aborted then break end
            if sc > cur_best then cur_best, cur_move = sc, mv end
            if cur_best > alpha then alpha = cur_best end
        end
        if aborted then break end
        best_move, reached = cur_move, depth
        for i, mv in ipairs(moves) do
            if mv == best_move then table.remove(moves, i); table.insert(moves, 1, mv); break end
        end
        if cur_best >= WIN - 100 or cur_best <= -WIN + 100 then break end
    end
    return best_move, reached
end
-- ENGINE END

local LEVELS = {
    { name = "Easy", depth = 2, random = 0.3 },
    { name = "Normal", depth = 6, random = 0 },
    { name = "Hard", depth = 14, random = 0 },
}

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("checkers")
    local vs_ai, level = true, 2
    local tally = { ai = { 0, 0, 0 }, p2 = { 0, 0, 0 } }
    local B, turn, over, result, quiet, last, busy, info, sel, moves, targets
    if st then
        local v = st:readSetting("vs_ai"); if v ~= nil then vs_ai = v end
        v = st:readSetting("level"); if LEVELS[v or 0] then level = v end
        v = st:readSetting("tally"); if type(v) == "table" and type(v.ai) == "table" and type(v.p2) == "table" then tally = v end
        v = st:readSetting("board")
        local okb = type(v) == "table" and #v == 64
        if okb then for i = 1, 64 do if type(v[i]) ~= "number" or not (v[i] >= 0 and v[i] <= 4) or v[i] % 1 ~= 0 then okb = false end end end
        if okb then
            B = v
            turn = st:readSetting("turn") or 1
            over = st:readSetting("over") or false
            result = st:readSetting("result")
            quiet = st:readSetting("quiet") or 0
            last = st:readSetting("last")
        end
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("vs_ai", vs_ai)
            st:saveSetting("level", level)
            st:saveSetting("tally", tally)
            st:saveSetting("board", B)
            st:saveSetting("turn", turn)
            st:saveSetting("over", over)
            st:saveSetting("result", result)
            st:saveSetting("quiet", quiet)
            st:saveSetting("last", last)
            st:flush()
        end)
    end

    local L = K.layout(2)
    local status = K.status(L.W, L.status, 40)
    local root, btn_mode, btn_level

    local function updateStatus()
        local t
        if over then
            if result == 0 then t = "Draw!"
            elseif vs_ai then t = (result == 1) and "You win!" or "AI wins!"
            else t = (result == 1 and "Black" or "White") .. " wins!" end
        elseif vs_ai then
            if turn == 1 then
                t = (info or "") .. "Your turn" .. ((moves[1] and moves[1].cap) and " - must jump" or "")
            else t = "AI thinking..." end
        else
            t = (turn == 1 and "Black" or "White") .. "'s turn" .. ((moves[1] and moves[1].cap) and " - must jump" or "")
        end
        status.set(t)
    end

    local function endGame(res)
        over, result = true, res
        local t = vs_ai and tally.ai or tally.p2
        if res == 0 then t[3] = t[3] + 1 else t[res] = t[res] + 1 end
    end

    local function nextTurn()
        turn = 3 - turn
        moves = genMoves(B, turn)
        if #moves == 0 then endGame(3 - turn)
        elseif quiet >= 80 then endGame(0) end
        save()
    end

    local function doMove(mv)
        local p = B[mv.from]
        make(B, mv)
        last = { mv.from, mv.to }
        if #mv.caps > 0 or p == 1 or p == 3 then quiet = 0 else quiet = quiet + 1 end
        sel, targets = nil, nil
        nextTurn()
    end

    local function aiTurn()
        local lv = LEVELS[level]
        local mv
        if lv.random > 0 and math.random() < lv.random then
            mv = moves[math.random(#moves)]
        else
            mv = aiPick(B, 2, lv.depth, 0.7)
        end
        if mv then
            doMove(mv)
            info = "AI moved.  "
        end
        busy = false
        updateStatus()
        root:refresh(over)
    end

    local function startAI()
        if vs_ai and not over and turn == 2 then
            busy = true
            UIManager:scheduleIn(0.2, aiTurn)
        end
    end

    local function newGame()
        B = newBoard()
        turn, over, result, quiet, last, info, sel, targets = 1, false, nil, 0, nil, nil, nil, nil
        busy = false
        moves = genMoves(B, 1)
        save()
        updateStatus()
    end

    if not B then
        newGame()
    else
        moves = genMoves(B, turn)
        busy = false
        updateStatus()
    end

    local function geom()
        local cell = math.floor((L.board - math.floor(46 * L.u)) / 8)
        return cell, math.floor((L.board - cell * 8) / 2)
    end

    local function paint(self, bb, x, y)
        local cell, ox = geom()
        local gx, gy = x + ox, y
        local gs = cell * 8
        for r = 1, 8 do
            for c = 1, 8 do
                local i = sq(r, c)
                local px, py = gx + (c - 1) * cell, gy + (r - 1) * cell
                local KK = package.loaded["ktkit"]
                if KK then KK.fill(bb, px, py, cell, cell, ((r + c) % 2 == 1) and KK.C.brown or KK.C.lbrown)
                else bb:paintRect(px, py, cell, cell, ((r + c) % 2 == 1) and Blitbuffer.COLOR_GRAY_9 or WHITE) end
                if last and (i == last[1] or i == last[2]) then
                    bb:paintBorder(px + 3, py + 3, cell - 6, cell - 6, 4, WHITE)
                end
            end
        end
        bb:paintBorder(gx, gy, gs, gs, 6, BLACK)
        local rad = math.floor(cell * 0.38)
        local ring = math.floor(8 * L.u)
        for i = 1, 64 do
            local p = B[i]
            local cx = gx + (COL[i] - 1) * cell + math.floor(cell / 2)
            local cy = gy + (ROW[i] - 1) * cell + math.floor(cell / 2)
            if p > 0 then
                local blk = sideOf(p) == 1
                local KK = package.loaded["ktkit"]
                if blk and KK then
                    KK.circle(bb, cx, cy, rad, BLACK); KK.circle(bb, cx, cy, rad - 4, KK.C.red)
                    KK.ring(bb, cx, cy, math.floor(rad * 0.7), WHITE, 3)
                elseif blk then
                    bb:paintCircle(cx, cy, rad, BLACK)
                    bb:paintCircle(cx, cy, math.floor(rad * 0.7), WHITE, 3)
                else
                    bb:paintCircle(cx, cy, rad, WHITE)
                    bb:paintCircle(cx, cy, rad, BLACK, ring)
                end
                if p == 2 or p == 4 then
                    K.drawText(bb, "K", math.floor(cell * 0.46), cx - rad, cy - rad, rad * 2, rad * 2, blk, true)
                end
                if sel == i then
                    bb:paintCircle(cx, cy, rad + math.floor(8 * L.u), BLACK, math.floor(7 * L.u))
                end
            end
        end
        if targets then
            for to in pairs(targets) do
                local cx = gx + (COL[to] - 1) * cell + math.floor(cell / 2)
                local cy = gy + (ROW[to] - 1) * cell + math.floor(cell / 2)
                bb:paintCircle(cx, cy, math.floor(cell * 0.30), WHITE)
                bb:paintCircle(cx, cy, math.floor(cell * 0.30), BLACK, math.floor(7 * L.u))
                bb:paintCircle(cx, cy, math.floor(cell * 0.10), BLACK)
            end
        end
        local line
        if vs_ai then
            line = string.format("You %d    AI %d    Draws %d", tally.ai[1], tally.ai[2], tally.ai[3])
        else
            line = string.format("Black %d    White %d    Draws %d", tally.p2[1], tally.p2[2], tally.p2[3])
        end
        K.drawText(bb, line, math.floor(32 * L.u), x, gy + gs + 2, L.board, L.board - gs - 2, false, false)
    end

    local function onTap(_, bx, by)
        if over or busy then return end
        if vs_ai and turn ~= 1 then return end
        local cell, ox = geom()
        local c = math.floor((bx - ox) / cell) + 1
        local r = math.floor(by / cell) + 1
        if bx < ox or c < 1 or c > 8 or r < 1 or r > 8 then return end
        local i = sq(r, c)
        if sel and targets and targets[i] then
            doMove(targets[i])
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
            return
        end
        local p = B[i]
        if p > 0 and sideOf(p) == turn then
            local t, any = {}, false
            for _, mv in ipairs(moves) do
                if mv.from == i then t[mv.to] = t[mv.to] or mv; any = true end
            end
            if any then
                sel, targets = i, t
            else
                sel, targets = nil, nil
                if moves[1] and moves[1].cap then status.set("You must jump!") end
            end
        else
            sel, targets = nil, nil
        end
        root:refresh()
    end

    local board = K.board(L.board, L.board, paint, onTap)

    local function modeText() return vs_ai and "vs AI" or "2 players" end
    local function levelText() return "AI: " .. LEVELS[level].name end
    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local row1 = K.row({
        { text = modeText(), callback = function()
            vs_ai = not vs_ai
            K.setBtn(btn_mode, modeText())
            newGame(); root:refresh(true)
        end },
        { text = levelText(), callback = function()
            level = level % #LEVELS + 1
            K.setBtn(btn_level, levelText())
            newGame(); root:refresh(true)
        end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    btn_mode, btn_level = row1.buttons[1], row1.buttons[2]
    local row2 = K.row({
        { text = "New Game", callback = function() newGame(); root:refresh(true) end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)

    root = K.root(L, {
        title = "Checkers", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    UIManager:show(root)
    root:refresh(true)
    startAI()
end

return __kt_app
