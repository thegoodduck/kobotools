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
-- ===== Hex logic =====
-- ENGINE START
-- cell index = r * N + c + 1 (r,c 0-based). player 1 (Black) connects top (r=0) to bottom (r=N-1);
-- player 2 (White) connects left (c=0) to right (c=N-1).
local N = 11
local NN = N * N
local DR = { 0, 0, -1, -1, 1, 1 }
local DC = { -1, 1, 0, 1, 0, -1 }
local NB = {}
for r = 0, N - 1 do
    for c = 0, N - 1 do
        local list = {}
        for k = 1, 6 do
            local rr, cc = r + DR[k], c + DC[k]
            if rr >= 0 and rr < N and cc >= 0 and cc < N then list[#list + 1] = rr * N + cc + 1 end
        end
        NB[r * N + c + 1] = list
    end
end

local function newBoard()
    local b = {}
    for i = 1, NN do b[i] = 0 end
    return b
end

-- flood fill: does `who` connect its edges? returns path (list of cells) or nil
local function winPath(b, who)
    local parent, queue, qh = {}, {}, 1
    for k = 0, N - 1 do
        local i = (who == 1) and (k + 1) or (k * N + 1)
        if b[i] == who then parent[i] = -1; queue[#queue + 1] = i end
    end
    while qh <= #queue do
        local i = queue[qh]; qh = qh + 1
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        if (who == 1 and r == N - 1) or (who == 2 and c == N - 1) then
            local path, x = {}, i
            while x ~= -1 do path[#path + 1] = x; x = parent[x] end
            return path
        end
        local nb = NB[i]
        for k = 1, #nb do
            local j = nb[k]
            if b[j] == who and not parent[j] then parent[j] = i; queue[#queue + 1] = j end
        end
    end
    return nil
end

local INF = 1e6
local Wd = {}
local inq = {}
local qbuf = {}
-- two-distance of `who` from its source edge to its target edge
local function twoDist(b, who)
    for i = 1, NN do Wd[i] = INF; inq[i] = false end
    local qh, qt = 1, 0
    local function push(i) if not inq[i] then inq[i] = true; qt = qt + 1; qbuf[qt] = i end end
    -- seed: edge cells have two virtual zero neighbours
    for k = 0, N - 1 do
        local i = (who == 1) and (k + 1) or (k * N + 1)
        if b[i] ~= 3 - who then
            Wd[i] = (b[i] == who) and 0 or 1
            push(i)
        end
    end
    local guard = 0
    while qh <= qt and guard < 20000 do
        guard = guard + 1
        local i = qbuf[qh]; qh = qh + 1
        inq[i] = false
        local nb = NB[i]
        local wi = Wd[i]
        for k = 1, #nb do
            local j = nb[k]
            if b[j] ~= 3 - who then
                -- recompute second smallest neighbour value of j
                local m1, m2 = INF, INF
                local nj = NB[j]
                for t = 1, #nj do
                    local v = Wd[nj[t]]
                    if v < m1 then m2 = m1; m1 = v elseif v < m2 then m2 = v end
                end
                local r, c = math.floor((j - 1) / N), (j - 1) % N
                local onEdge = (who == 1 and r == 0) or (who == 2 and c == 0)
                if onEdge then m2 = 0 end
                local cost = (b[j] == who) and 0 or 1
                local nv = m2 + cost
                if nv < Wd[j] then Wd[j] = nv; push(j) end
            end
        end
    end
    local best = INF
    for k = 0, N - 1 do
        local i = (who == 1) and ((N - 1) * N + k + 1) or (k * N + N)
        if Wd[i] < best then best = Wd[i] end
    end
    return best
end

local function evalBoard(b, me)
    return twoDist(b, 3 - me) - twoDist(b, me)
end

local function centerBias(i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local m = (N - 1) / 2
    return -(math.abs(r - m) + math.abs(c - m)) * 0.01
end

-- 1-ply search with two-distance evaluation; returns cell
local function chooseMove(b, me)
    local cands, any = {}, false
    for i = 1, NN do if b[i] ~= 0 then any = true break end end
    if not any then
        local m = math.floor((N + 1) / 2)
        return (m - 1) * N + m
    end
    -- candidates: empty cells within distance 2 of any stone
    local near = {}
    for i = 1, NN do
        if b[i] ~= 0 then
            near[i] = true
            for _, j in ipairs(NB[i]) do
                near[j] = true
                for _, k in ipairs(NB[j]) do near[k] = true end
            end
        end
    end
    for i = 1, NN do if b[i] == 0 and near[i] then cands[#cands + 1] = i end end
    table.sort(cands, function(x, y) return centerBias(x) > centerBias(y) end)
    -- immediate win / forced block
    for _, i in ipairs(cands) do
        b[i] = me
        local w = winPath(b, me)
        b[i] = 0
        if w then return i end
    end
    local block
    for _, i in ipairs(cands) do
        b[i] = 3 - me
        local w = winPath(b, 3 - me)
        b[i] = 0
        if w then block = i break end
    end
    if block then return block end
    local t0 = os.clock()
    local best, bs = cands[1], -1e18
    for n, i in ipairs(cands) do
        b[i] = me
        local sc = evalBoard(b, me) + centerBias(i) + math.random() * 0.005
        b[i] = 0
        if sc > bs then best, bs = i, sc end
        if n > 8 and os.clock() - t0 > 0.7 then break end
    end
    return best
end

-- should the second player swap the opening stone? (central-ish openings are strong)
local function wantSwap(cell)
    local r, c = math.floor((cell - 1) / N), (cell - 1) % N
    return r >= 2 and r <= N - 3 and c >= 2 and c <= N - 3
end
-- ENGINE END
-- ===== end logic =====
-- ===== Hex UI =====
local GRAY_9, GRAY_B, GRAY_D, GRAY_E = Blitbuffer.COLOR_GRAY_9, Blitbuffer.COLOR_GRAY_B, Blitbuffer.COLOR_GRAY_D, Blitbuffer.COLOR_GRAY_E
local SQ3 = math.sqrt(3)

-- filled pointy-top hexagon of circumradius s centred at cx,cy
local function fillHex(bb, cx, cy, s, color)
    local hw = s * SQ3 / 2
    local half = s / 2
    for dy = -s, s do
        local a = math.abs(dy)
        local w
        if a <= half then w = hw else w = hw * (s - a) / half end
        w = math.floor(w)
        if w > 0 then bb:paintRect(cx - w, cy + dy, 2 * w, 1, color) end
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("hex")
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 36)
    local root, btn_mode, btn_swapopt
    local b, turn, over, last = newBoard(), 1, false, nil
    local winp = nil
    local mode, swapRule = "ai", false
    local hist = {}
    local tally = { ai = { 0, 0 }, two = { 0, 0 } }
    local msg, busy = nil, false
    local nmoves = 0

    if st then
        local v = st:readSetting("mode"); if v == "ai" or v == "two" then mode = v end
        v = st:readSetting("swap"); if v ~= nil then swapRule = v and true or false end
        v = st:readSetting("tally")
        if type(v) == "table" then
            for _, k in ipairs({ "ai", "two" }) do
                if type(v[k]) == "table" then
                    tally[k][1] = tonumber(v[k][1]) or 0; tally[k][2] = tonumber(v[k][2]) or 0
                end
            end
        end
        v = st:readSetting("game")
        if type(v) == "table" and type(v.b) == "table" and #v.b == NN and (v.turn == 1 or v.turn == 2) then
            local ok = true
            for i = 1, NN do if v.b[i] ~= 0 and v.b[i] ~= 1 and v.b[i] ~= 2 then ok = false break end end
            if ok then
                b, turn, last = v.b, v.turn, v.last
                for i = 1, NN do if b[i] ~= 0 then nmoves = nmoves + 1 end end
                winp = winPath(b, 1) or winPath(b, 2)
                over = winp ~= nil
            end
        end
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("mode", mode); st:saveSetting("swap", swapRule)
            st:saveSetting("tally", tally)
            st:saveSetting("game", { b = b, turn = turn, last = last })
            st:flush()
        end)
    end

    local function pname(who)
        if mode == "ai" then return who == 1 and "You (Red)" or "Computer (Blue)" end
        return who == 1 and "Red" or "Blue"
    end
    local function canSwap()
        return swapRule and not over and nmoves == 1 and turn == 2 and not busy
            and (mode == "two" or false)
    end

    local function statusText()
        if msg then return msg end
        if over then
            local w = b[winp[1]]
            if mode == "ai" then return w == 1 and "You win!" or "Computer wins." end
            return (w == 1 and "Red" or "Blue") .. " wins!"
        end
        if busy then return "Computer is thinking..." end
        return pname(turn) .. " to move"
    end

    local function refresh(full)
        status.set(statusText())
        if btn_mode then K.setBtn(btn_mode, mode == "ai" and "vs AI" or "2 Players", false) end
        if btn_swapopt then K.setBtn(btn_swapopt, swapRule and "Swap: on" or "Swap: off", false) end
        root:refresh(full)
    end

    local function afterMove(who)
        nmoves = nmoves + 1
        local path = winPath(b, who)
        if path then
            over, winp = true, path
            tally[mode][who] = tally[mode][who] + 1
        else
            turn = 3 - who
        end
    end

    local aiTurn
    aiTurn = function()
        busy = true
        refresh(false)
        UIManager:scheduleIn(0.3, function()
            if not busy then return end
            busy = false
            hist[#hist + 1] = { b = { unpack52(b) }, turn = 2, last = last, n = nmoves }
            if swapRule and nmoves == 1 and wantSwap(last) then
                -- swap: transpose the opening stone and give it to White
                local r, c = math.floor((last - 1) / N), (last - 1) % N
                b[last] = 0
                local ni = c * N + r + 1
                b[ni] = 2
                last = ni
                turn = 1
                msg = "Computer swapped your opening stone"
            else
                local m = chooseMove(b, 2)
                b[m] = 2
                last = m
                msg = nil
                afterMove(2)
            end
            if over then save() refresh(true) return end
            save()
            refresh(nmoves % 10 == 0)
        end)
    end

    local function play(i)
        if busy or over or b[i] ~= 0 then return end
        if mode == "ai" and turn ~= 1 then return end
        hist[#hist + 1] = { b = { unpack52(b) }, turn = turn, last = last, n = nmoves }
        if #hist > 200 then table.remove(hist, 1) end
        local who = turn
        b[i] = who
        last = i
        msg = nil
        afterMove(who)
        save()
        refresh(over or nmoves % 10 == 0)
        if not over and mode == "ai" and turn == 2 then aiTurn() end
    end

    local function doSwap()
        if not swapRule then msg = "Swap rule is off (toggle it first)" refresh(false) return end
        if not canSwap() then
            msg = (mode == "ai") and "Swap is decided by the computer" or "Swap only after Red's first move"
            refresh(false) return
        end
        hist[#hist + 1] = { b = { unpack52(b) }, turn = turn, last = last, n = nmoves }
        local r, c = math.floor((last - 1) / N), (last - 1) % N
        b[last] = 0
        local ni = c * N + r + 1
        b[ni] = 2
        last, turn = ni, 1
        msg = "Blue swapped - Red to move"
        save(); refresh(false)
    end

    local function newGame()
        busy = false
        b, turn, over, last, hist, msg, winp, nmoves = newBoard(), 1, false, nil, {}, nil, nil, 0
        save()
        refresh(true)
    end
    local function undo()
        if busy then return end
        local h
        if mode == "ai" then
            while #hist > 0 do
                local x = table.remove(hist)
                if x.turn == 1 then h = x break end
            end
        else
            h = table.remove(hist)
        end
        if not h then msg = "Nothing to undo" refresh(false) return end
        b, turn, last, nmoves = h.b, h.turn, h.last, h.n
        over, winp, msg = false, nil, nil
        save()
        refresh(false)
    end

    -- ---- geometry ----
    local BW = L.W - 2 * L.side
    local hw = math.floor(BW / (N + (N - 1) / 2 + 0.8) / 2) * 2   -- hex width (even)
    local s = math.floor(hw / SQ3 + 0.5)
    hw = math.floor(s * SQ3)
    local rowh = math.floor(s * 1.5)
    local BH = rowh * (N - 1) + 2 * s
    local totalW = hw * (N - 1) + math.floor(hw * (N - 1) / 2) + hw
    local ox = math.floor((BW - totalW) / 2) + math.floor(hw / 2)
    local oy = 60 + s
    local function center(i)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        return ox + c * hw + math.floor(r * hw / 2), oy + r * rowh
    end

    local function onTap(_, px, py)
        if busy or over then return end
        local rr = math.floor((py - oy) / rowh + 0.5)
        local best, bd = nil, 1e18
        for r = math.max(0, rr - 1), math.min(N - 1, rr + 1) do
            local cc = math.floor((px - ox - r * hw / 2) / hw + 0.5)
            for c = math.max(0, cc - 1), math.min(N - 1, cc + 1) do
                local cx, cy = center(r * N + c + 1)
                local d = (px - cx) ^ 2 + (py - cy) ^ 2
                if d < bd then bd, best = d, r * N + c + 1 end
            end
        end
        if best and bd <= (s * 1.05) ^ 2 then
            if b[best] ~= 0 then msg = "Cell taken" refresh(false) return end
            play(best)
        end
    end

    -- Red's edges are solid, Blue's hollow (readable in black & white); on colour they're filled
    -- with the owner's colour as well
    local function edgeLine(bb, x1, y1, x2, y2, who)
        K.line(bb, x1, y1, x2, y2, 14, BLACK)
        local KK = package.loaded["ktkit"]
        if KK then
            KK.line(bb, x1, y1, x2, y2, who == 1 and 8 or 6, who == 1 and KK.C.red or KK.C.blue)
        elseif who == 2 then
            K.line(bb, x1, y1, x2, y2, 4, WHITE)
        end
    end

    local function paint(self, bb, bx, by)
        bb:paintRect(bx, by, BW, L.board, WHITE)
        -- cells
        for i = 1, NN do
            local cx, cy = center(i)
            cx, cy = bx + cx, by + cy
            fillHex(bb, cx, cy, s, BLACK)
            fillHex(bb, cx, cy, s - 2, WHITE)
        end
        -- edge borders: Black = solid, White = hollow
        for k = 0, N - 1 do
            local ax, ay = center(k + 1)          -- top row
            ax, ay = bx + ax, by + ay
            edgeLine(bb, ax - hw / 2, ay - s / 2, ax, ay - s, 1)
            edgeLine(bb, ax, ay - s, ax + hw / 2, ay - s / 2, 1)
            local cx, cy = center((N - 1) * N + k + 1)  -- bottom row
            cx, cy = bx + cx, by + cy
            edgeLine(bb, cx - hw / 2, cy + s / 2, cx, cy + s, 1)
            edgeLine(bb, cx, cy + s, cx + hw / 2, cy + s / 2, 1)
            local lx, ly = center(k * N + 1)        -- left column
            lx, ly = bx + lx, by + ly
            edgeLine(bb, lx - hw / 2, ly - s / 2, lx - hw / 2, ly + s / 2, 2)
            if k < N - 1 then edgeLine(bb, lx - hw / 2, ly + s / 2, lx, ly + s, 2) end
            if k == 0 then edgeLine(bb, lx - hw / 2, ly - s / 2, lx, ly - s, 2) end
            local rx, ry = center(k * N + N)       -- right column
            rx, ry = bx + rx, by + ry
            edgeLine(bb, rx + hw / 2, ry - s / 2, rx + hw / 2, ry + s / 2, 2)
            if k > 0 then edgeLine(bb, rx + hw / 2, ry - s / 2, rx, ry - s, 2) end
            if k == N - 1 then edgeLine(bb, rx + hw / 2, ry + s / 2, rx, ry + s, 2) end
        end
        -- stones
        local sr = math.floor(s * 0.78)
        local onwin = {}
        if winp then for _, i in ipairs(winp) do onwin[i] = true end end
        for i = 1, NN do
            local v = b[i]
            if v ~= 0 then
                local cx, cy = center(i)
                cx, cy = bx + cx, by + cy
                local KK = package.loaded["ktkit"]
                if KK then
                    KK.circle(bb, cx, cy, sr, BLACK); KK.circle(bb, cx, cy, sr - 4, v == 1 and KK.C.red or KK.C.blue)
                elseif v == 1 then
                    bb:paintCircle(cx, cy, sr, BLACK, sr)
                else
                    bb:paintCircle(cx, cy, sr, BLACK, sr)
                    bb:paintCircle(cx, cy, sr - 4, WHITE, sr - 4)
                end
                if onwin[i] then
                    bb:paintCircle(cx, cy, math.floor(sr * 0.38), v == 1 and WHITE or BLACK, math.floor(sr * 0.38))
                elseif i == last then
                    bb:paintCircle(cx, cy, math.floor(sr * 0.25), v == 1 and WHITE or BLACK, math.floor(sr * 0.25))
                end
            end
        end
        -- legend / info
        local iy = by + oy + rowh * (N - 1) + s + 50
        local nb, nw = 0, 0
        for i = 1, NN do if b[i] == 1 then nb = nb + 1 elseif b[i] == 2 then nw = nw + 1 end end
        K.drawText(bb, "Red: connect top and bottom (solid red edges)", 30, bx, iy, BW, 40, false, true)
        K.drawText(bb, "Blue: connect left and right (blue edges)", 30, bx, iy + 44, BW, 40, false, true)
        local t = tally[mode]
        local a, c = (mode == "ai") and "You" or "Red", (mode == "ai") and "CPU" or "Blue"
        K.drawText(bb, string.format("Wins:  %s %d   %s %d      Stones %d / %d", a, t[1], c, t[2], nb, nw), 32,
            bx, iy + 100, BW, 44, false, false)
        if swapRule then
            K.drawText(bb, "Swap rule: Blue may take over Red's opening move", 26, bx, iy + 148, BW, 36, false, false)
        end
    end

    local board = K.board(BW, L.board, paint, onTap)
    local row1 = K.row({
        { text = "New", callback = newGame },
        { text = "vs AI", callback = function() mode = (mode == "ai") and "two" or "ai"; newGame() end },
        { text = "Swap: off", callback = function() swapRule = not swapRule; newGame() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    btn_mode, btn_swapopt = row1.buttons[2], row1.buttons[3]
    local row2 = K.row({
        { text = "Swap!", callback = doSwap },
        { text = "Undo", callback = undo },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)

    root = K.root(L, { title = "Hex", status = status, board = board, rows = { row1, row2 }, on_close = on_close })
    UIManager:show(root)
    refresh(true)
    if not over and mode == "ai" and turn == 2 then aiTurn() end
end

return __kt_app
