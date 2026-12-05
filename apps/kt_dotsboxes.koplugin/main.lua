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
            background = Blitbuffer.ColorRGB32(255, 221, 238, 0xFF),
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
        background = Blitbuffer.ColorRGB32(208, 48, 128, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Dots and Boxes (5x5 boxes) =====
-- ENGINE START
local NB = 5                       -- boxes per side
local NLINES = 2 * NB * (NB + 1)   -- 60
local NBOX = NB * NB
-- lines 1..30: horizontal H(r,c) r=1..6 c=1..5 ; 31..60: vertical V(r,c) r=1..5 c=1..6
local function hId(r, c) return (r - 1) * NB + c end
local function vId(r, c) return NB * (NB + 1) + (r - 1) * (NB + 1) + c end
local function bId(r, c) return (r - 1) * NB + c end
local LINE_BOXES, BOX_LINES = {}, {}
for l = 1, NLINES do LINE_BOXES[l] = {} end
for r = 1, NB do
    for c = 1, NB do
        local b = bId(r, c)
        local ls = { hId(r, c), hId(r + 1, c), vId(r, c), vId(r, c + 1) }
        BOX_LINES[b] = ls
        for _, l in ipairs(ls) do table.insert(LINE_BOXES[l], b) end
    end
end

-- S = { drawn = {line -> 0/1/2 who}, sides = {box -> n}, owner = {box -> 0/1/2}, left = boxes unowned, log = {} }
local function newState()
    local S = { drawn = {}, sides = {}, owner = {}, left = NBOX, log = {} }
    for l = 1, NLINES do S.drawn[l] = 0 end
    for b = 1, NBOX do S.sides[b] = 0; S.owner[b] = 0 end
    return S
end

-- draw line l for player p; returns number of boxes completed
local function draw(S, l, p)
    S.drawn[l] = p
    local done = 0
    local lb = LINE_BOXES[l]
    for k = 1, #lb do
        local b = lb[k]
        S.sides[b] = S.sides[b] + 1
        if S.sides[b] == 4 then S.owner[b] = p; done = done + 1 end
    end
    S.left = S.left - done
    return done
end

local function undraw(S, l)
    local p = S.drawn[l]
    S.drawn[l] = 0
    local lb = LINE_BOXES[l]
    local done = 0
    for k = 1, #lb do
        local b = lb[k]
        if S.sides[b] == 4 then S.owner[b] = 0; done = done + 1 end
        S.sides[b] = S.sides[b] - 1
    end
    S.left = S.left + done
end

-- lines that complete a box right now
local function capturable(S)
    local res = {}
    for b = 1, NBOX do
        if S.sides[b] == 3 then
            for _, l in ipairs(BOX_LINES[b]) do
                if S.drawn[l] == 0 then res[#res + 1] = l end
            end
        end
    end
    return res
end

-- lines that do not give a box its 3rd side
local function safeLines(S)
    local res = {}
    for l = 1, NLINES do
        if S.drawn[l] == 0 then
            local ok = true
            for _, b in ipairs(LINE_BOXES[l]) do if S.sides[b] >= 2 then ok = false; break end end
            if ok then res[#res + 1] = l end
        end
    end
    return res
end

-- how many boxes would a greedy opponent grab after I draw line l
local function giftCount(S, l)
    local n = 0
    local stack = { l }
    n = n - draw(S, l, 1) * 0
    while true do
        local c = capturable(S)
        if #c == 0 then break end
        n = n + draw(S, c[1], 2)
        stack[#stack + 1] = c[1]
    end
    for i = #stack, 1, -1 do undraw(S, stack[i]) end
    return n
end

local function makesTwoThree(S, l)
    draw(S, l, 1)
    local n = 0
    for b = 1, NBOX do if S.sides[b] == 3 then n = n + 1 end end
    undraw(S, l)
    return n
end

-- exact negamax with memo (only for small endgames). Returns best (my boxes - opp boxes) from now on.
local function solveExact(S, budget)
    local clock = os.clock
    local deadline = clock() + budget
    local memo = {}
    local nodes, aborted = 0, false
    local lo, hi = 0, 0
    local function bit(l) return (l <= 30) and 2 ^ (l - 1) or 2 ^ (l - 31) end
    local function V()
        if S.left == 0 then return 0 end
        nodes = nodes + 1
        if nodes % 256 == 0 and clock() > deadline then aborted = true end
        if aborted then return 0 end
        local row = memo[hi]
        if row then local v = row[lo]; if v then return v end else row = {}; memo[hi] = row end
        local best = -99
        for l = 1, NLINES do
            if S.drawn[l] == 0 then
                local done = draw(S, l, 1)
                if l <= 30 then lo = lo + bit(l) else hi = hi + bit(l) end
                local v
                if done > 0 then v = done + V() else v = -V() end
                if l <= 30 then lo = lo - bit(l) else hi = hi - bit(l) end
                undraw(S, l)
                if aborted then return 0 end
                if v > best then best = v end
            end
        end
        row[lo] = best
        return best
    end
    -- value of every move at the root
    local vals = {}
    local lo0, hi0 = 0, 0
    for l = 1, NLINES do if S.drawn[l] ~= 0 then if l <= 30 then lo = lo + bit(l) else hi = hi + bit(l) end end end
    for l = 1, NLINES do
        if S.drawn[l] == 0 then
            local done = draw(S, l, 1)
            if l <= 30 then lo = lo + bit(l) else hi = hi + bit(l) end
            local v
            if done > 0 then v = done + V() else v = -V() end
            if l <= 30 then lo = lo - bit(l) else hi = hi - bit(l) end
            undraw(S, l)
            if aborted then return nil end
            vals[l] = v
        end
    end
    return vals
end

local function undrawnCount(S)
    local n = 0
    for l = 1, NLINES do if S.drawn[l] == 0 then n = n + 1 end end
    return n
end

local function pick(t) return t[math.random(#t)] end

-- choose a line for the player to move. level 1 greedy, 2 + avoid 3rd side, 3 + chain control / endgame solve
-- turn_caps: boxes already captured in the current turn
local function aiChoose(S, level, turn_caps, budget)
    local cap = capturable(S)
    if level == 3 then
        local n = undrawnCount(S)
        if n <= 16 and (budget or 0.6) > 0.05 then
            local vals = solveExact(S, budget or 0.6)
            if vals then
                local best, bl = -99, {}
                for l, v in pairs(vals) do
                    if v > best then best, bl = v, { l } elseif v == best then bl[#bl + 1] = l end
                end
                -- among equal moves prefer captures
                local cs = {}
                for _, l in ipairs(bl) do
                    for _, c in ipairs(cap) do if c == l then cs[#cs + 1] = l end end
                end
                if #cs > 0 then return pick(cs) end
                return pick(bl)
            end
        end
    end
    if #cap > 0 then
        if level == 3 then
            -- end-of-chain double deal: X capturable via m, Y across m has two sides
            local dom = {}
            local others = false
            for _, m in ipairs(cap) do
                local lb = LINE_BOXES[m]
                local isdom = false
                if #lb == 2 then
                    for k = 1, 2 do
                        local x, y = lb[k], lb[3 - k]
                        if S.sides[x] == 3 and S.sides[y] == 2 then
                            for _, nl in ipairs(BOX_LINES[y]) do
                                if nl ~= m and S.drawn[nl] == 0 then
                                    local ok = true
                                    for _, z in ipairs(LINE_BOXES[nl]) do
                                        if z ~= y and S.sides[z] >= 2 then ok = false end
                                    end
                                    if ok then isdom = true; dom[#dom + 1] = { m = m, n = nl } end
                                end
                            end
                        end
                    end
                end
                if not isdom then others = true end
            end
            if not others and #dom > 0 and (turn_caps or 0) >= 1 and S.left - 2 >= 3 then
                return dom[1].n
            end
        end
        -- prefer captures that do not hand over extra boxes: any is fine
        return pick(cap)
    end
    if level == 1 then
        local free = {}
        for l = 1, NLINES do if S.drawn[l] == 0 then free[#free + 1] = l end end
        return pick(free)
    end
    local safe = safeLines(S)
    if #safe > 0 then return pick(safe) end
    -- forced to sacrifice: give away as little as possible
    local best, bl = 99, {}
    for l = 1, NLINES do
        if S.drawn[l] == 0 then
            local g = giftCount(S, l)
            if g < best then best, bl = g, { l } elseif g == best then bl[#bl + 1] = l end
        end
    end
    if best == 2 then
        local hh = {}
        for _, l in ipairs(bl) do if makesTwoThree(S, l) >= 2 then hh[#hh + 1] = l end end
        if #hh > 0 then return pick(hh) end
    end
    return pick(bl)
end
-- ENGINE END

local LEVELS = { { name = "Easy" }, { name = "Normal" }, { name = "Hard" } }

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dotsboxes = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("dotsboxes")
    local vs_ai, level = true, 2
    local S, turn, score, over, lastset, prev, busy, caps_now
    local tally = { 0, 0, 0 }
    if st then
        local v = st:readSetting("vs_ai"); if v ~= nil then vs_ai = v end
        v = st:readSetting("level"); if LEVELS[v or 0] then level = v end
        v = st:readSetting("tally"); if type(v) == "table" and #v == 3 then tally = v end
        v = st:readSetting("game")
        if type(v) == "table" and v.drawn and #v.drawn == NLINES and v.turn then
            S = newState()
            for l = 1, NLINES do if v.drawn[l] ~= 0 then draw(S, l, v.drawn[l]) end end
            for b = 1, NBOX do S.owner[b] = v.owner[b] or 0 end
            turn, over, lastset = v.turn, v.over or false, v.lastset or {}
            score = { 0, 0 }
            for b = 1, NBOX do if S.owner[b] > 0 then score[S.owner[b]] = score[S.owner[b]] + 1 end end
        end
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("vs_ai", vs_ai)
            st:saveSetting("level", level)
            st:saveSetting("tally", tally)
            st:saveSetting("game", { drawn = S.drawn, owner = S.owner, turn = turn, over = over, lastset = lastset })
            st:flush()
        end)
    end

    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local root, btn_mode, btn_level

    local function names()
        if vs_ai then return "You", "AI" end
        return "P1", "P2"
    end

    local function updateStatus()
        local a, b = names()
        local t = string.format("%s %d : %s %d", a, score[1], b, score[2])
        if over then
            if score[1] == score[2] then t = t .. "  -  Draw!"
            elseif score[1] > score[2] then t = t .. "  -  " .. (vs_ai and "You win!" or "P1 wins!")
            else t = t .. "  -  " .. (vs_ai and "AI wins!" or "P2 wins!") end
        elseif vs_ai and turn == 2 then
            t = t .. "  -  AI thinking..."
        else
            t = t .. "  -  " .. ((turn == 1) and a or b) .. (vs_ai and " to move" or "'s move")
        end
        status.set(t)
    end

    -- play a line for the current player; handles turn change and game end
    local function play(l)
        local done = draw(S, l, turn)
        lastset[#lastset + 1] = l
        score[turn] = score[turn] + done
        if S.left == 0 then
            over = true
            local t = tally
            if score[1] > score[2] then t[1] = t[1] + 1 elseif score[1] < score[2] then t[2] = t[2] + 1 else t[3] = t[3] + 1 end
        elseif done == 0 then
            turn = 3 - turn
            caps_now = 0
        else
            caps_now = caps_now + done
        end
        return done
    end

    local function snapshot()
        local s = { drawn = {}, owner = {}, turn = turn, score = { score[1], score[2] }, lastset = lastset, over = over }
        for l = 1, NLINES do s.drawn[l] = S.drawn[l] end
        for b = 1, NBOX do s.owner[b] = S.owner[b] end
        return s
    end
    local function restore(s)
        S = newState()
        for l = 1, NLINES do if s.drawn[l] ~= 0 then draw(S, l, s.drawn[l]) end end
        for b = 1, NBOX do S.owner[b] = s.owner[b] end
        turn, score, lastset, over = s.turn, { s.score[1], s.score[2] }, s.lastset, s.over
        caps_now = 0
    end

    local function aiTurn()
        lastset = {}
        local guard = 0
        local t0 = os.clock()
        while turn == 2 and not over and guard < 80 do
            guard = guard + 1
            local l = aiChoose(S, level, caps_now, math.min(0.6, 1.1 - (os.clock() - t0)))
            play(l)
        end
        busy = false
        save()
        updateStatus()
        root:refresh(over)
    end

    local function maybeAI()
        if vs_ai and not over and turn == 2 then
            busy = true
            UIManager:scheduleIn(0.2, aiTurn)
        end
    end

    local function newGame()
        S = newState()
        turn, score, over, lastset, prev, busy, caps_now = 1, { 0, 0 }, false, {}, nil, false, 0
        save()
        updateStatus()
    end
    if not S then
        newGame()
    else
        score = score or { 0, 0 }
        busy, caps_now = false, 0
        updateStatus()
    end

    -- geometry
    local pad = math.floor(46 * L.u)
    local sp = math.floor((L.board - 2 * pad) / NB)
    local ox = math.floor((L.board - sp * NB) / 2)
    local oy = math.floor(pad * 0.4)
    local lt = math.max(8, math.floor(16 * L.u))

    local function lineEnds(l)
        if l <= NB * (NB + 1) then
            local r, c = math.floor((l - 1) / NB) + 1, (l - 1) % NB + 1
            return (c - 1) * sp, (r - 1) * sp, c * sp, (r - 1) * sp
        end
        local k = l - NB * (NB + 1)
        local r, c = math.floor((k - 1) / (NB + 1)) + 1, (k - 1) % (NB + 1) + 1
        return (c - 1) * sp, (r - 1) * sp, (c - 1) * sp, r * sp
    end

    local function paint(self, bb, x, y)
        local gx, gy = x + ox, y + oy
        local a, b = names()
        -- box fills
        for r = 1, NB do
            for c = 1, NB do
                local o = S.owner[bId(r, c)]
                if o > 0 then
                    local px, py = gx + (c - 1) * sp, gy + (r - 1) * sp
                    local KK = package.loaded["ktkit"]
                    if KK then KK.fill(bb, px + math.floor(lt / 2) + 2, py + math.floor(lt / 2) + 2, sp - lt - 3, sp - lt - 3, o == 1 and KK.C.lred or KK.C.lblue)
                    else bb:paintRect(px + math.floor(lt / 2) + 2, py + math.floor(lt / 2) + 2, sp - lt - 3, sp - lt - 3, o == 1 and Blitbuffer.COLOR_GRAY_B or Blitbuffer.COLOR_GRAY_E) end
                    local ch = (o == 1) and a:sub(1, 1) or b:sub(1, 1)
                    if not vs_ai then ch = tostring(o) end
                    K.drawText(bb, ch, math.floor(sp * 0.42), px, py, sp, sp, false, true)
                end
            end
        end
        -- lines
        local islast = {}
        for _, l in ipairs(lastset) do islast[l] = true end
        for l = 1, NLINES do
            local x1, y1, x2, y2 = lineEnds(l)
            if S.drawn[l] == 0 then
                K.line(bb, gx + x1, gy + y1, gx + x2, gy + y2, 3, Blitbuffer.COLOR_GRAY_9)
            else
                K.line(bb, gx + x1, gy + y1, gx + x2, gy + y2, lt, BLACK)
                if islast[l] then
                    local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
                    bb:paintCircle(gx + math.floor(mx), gy + math.floor(my), math.floor(lt * 0.28), WHITE)
                end
            end
        end
        -- dots
        local dr = math.floor(lt * 0.95)
        for r = 0, NB do
            for c = 0, NB do
                bb:paintCircle(gx + c * sp, gy + r * sp, dr, BLACK)
            end
        end
        local line = string.format("You %d  AI %d  Draws %d", tally[1], tally[2], tally[3])
        if not vs_ai then line = string.format("P1 %d  P2 %d  Draws %d", tally[1], tally[2], tally[3]) end
        K.drawText(bb, line, math.floor(32 * L.u), x, gy + NB * sp + 4, L.board, L.board - oy - NB * sp - 4, false, false)
    end

    local function onTap(_, bx, by)
        if over or busy then return end
        if vs_ai and turn ~= 1 then return end
        local px, py = bx - ox, by - oy
        local best, bl = sp * 0.52, nil
        for l = 1, NLINES do
            if S.drawn[l] == 0 then
                local x1, y1, x2, y2 = lineEnds(l)
                local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
                local d = math.abs(px - mx) + math.abs(py - my) -- diamond region
                -- shrink along the line direction for fairness
                if d < best then best, bl = d, l end
            end
        end
        if not bl then return end
        if turn == 1 or not vs_ai then
            if not caps_now or caps_now == 0 then prev = snapshot() end
        end
        if caps_now == 0 then lastset = {} end
        play(bl)
        save()
        updateStatus()
        root:refresh(over)
        if vs_ai and turn == 2 and not over then
            busy = true
            UIManager:scheduleIn(0.15, aiTurn)
        end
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
        { text = "Undo", callback = function()
            if busy or not prev then return end
            restore(prev); prev = nil
            save(); updateStatus(); root:refresh()
        end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)
    btn_mode, btn_level = row1.buttons[1], row1.buttons[2]
    local row2 = K.row({
        { text = "New Game", callback = function() newGame(); root:refresh(true) end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)

    root = K.root(L, {
        title = "Dots and Boxes", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    UIManager:show(root)
    root:refresh(true)
    maybeAI()
end

return WidgetContainer:extend{ name = "kt_dotsboxes", is_doc_only = false }
