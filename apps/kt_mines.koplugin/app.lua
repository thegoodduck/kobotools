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

-- ===== Minesweeper =====
-- ENGINE START
local DIFFS = {
    { key = "easy", name = "Easy", cols = 8, rows = 8, mines = 10 },
    { key = "medium", name = "Medium", cols = 10, rows = 10, mines = 18 },
    { key = "hard", name = "Hard", cols = 14, rows = 14, mines = 40 },
}
local HIDDEN, OPEN, FLAG = 0, 1, 2

local function newField(d)
    local n = d.cols * d.rows
    local F = { d = d, n = n, mine = {}, state = {}, adj = {}, started = false, over = false, won = false,
        flags = 0, opened = 0, hit = nil }
    for i = 1, n do F.mine[i] = false; F.state[i] = HIDDEN; F.adj[i] = 0 end
    return F
end

local function neighbors(F, i)
    local cols, rows = F.d.cols, F.d.rows
    local r, c = math.floor((i - 1) / cols), (i - 1) % cols
    local out = {}
    for dr = -1, 1 do
        for dc = -1, 1 do
            if not (dr == 0 and dc == 0) then
                local rr, cc = r + dr, c + dc
                if rr >= 0 and rr < rows and cc >= 0 and cc < cols then
                    out[#out + 1] = rr * cols + cc + 1
                end
            end
        end
    end
    return out
end

local function computeAdj(F)
    for i = 1, F.n do
        local cnt = 0
        for _, j in ipairs(neighbors(F, i)) do if F.mine[j] then cnt = cnt + 1 end end
        F.adj[i] = cnt
    end
end

-- Can the board be cleared from the first tap by logic alone (no guessing)? Uses the rules a
-- player uses: a number whose mines are all flagged opens the rest; a number with as many hidden
-- neighbours as missing mines flags them all; and the same two rules on the difference between two
-- numbers whose hidden neighbours contain one another.
local function solvable(F, safe)
    local st, known = {}, 0 -- 0 hidden, 1 open, 2 mine (deduced)
    for i = 1, F.n do st[i] = 0 end
    local nbs = {}
    for i = 1, F.n do nbs[i] = neighbors(F, i) end
    local function open(i)
        local stack = { i }
        while #stack > 0 do
            local k = table.remove(stack)
            if st[k] == 0 then
                if F.mine[k] then return false end
                st[k] = 1; known = known + 1
                if F.adj[k] == 0 then for _, j in ipairs(nbs[k]) do if st[j] == 0 then stack[#stack + 1] = j end end end
            end
        end
        return true
    end
    if not open(safe) then return false end
    local goal = F.n - F.d.mines
    local progress = true
    while progress and known < goal do
        progress = false
        -- each open number: hidden neighbours and mines still missing
        local info = {}
        for i = 1, F.n do
            if st[i] == 1 and F.adj[i] > 0 then
                local hid, flagged = {}, 0
                for _, j in ipairs(nbs[i]) do
                    if st[j] == 0 then hid[#hid + 1] = j elseif st[j] == 2 then flagged = flagged + 1 end
                end
                if #hid > 0 then
                    local need = F.adj[i] - flagged
                    if need == 0 then
                        for _, j in ipairs(hid) do if st[j] == 0 then open(j) end end
                        progress = true
                    elseif need == #hid then
                        for _, j in ipairs(hid) do st[j] = 2 end
                        progress = true
                    else
                        info[#info + 1] = { hid = hid, need = need }
                    end
                end
            end
        end
        if not progress then
            -- subset rule between pairs of numbers
            for a = 1, #info do
                local A = info[a]
                local inA = {}
                for _, j in ipairs(A.hid) do inA[j] = true end
                for b = 1, #info do
                    local B = info[b]
                    if a ~= b and #B.hid > #A.hid then
                        local sub, rest = true, {}
                        local inB = {}
                        for _, j in ipairs(B.hid) do inB[j] = true; if not inA[j] then rest[#rest + 1] = j end end
                        for _, j in ipairs(A.hid) do if not inB[j] then sub = false break end end
                        if sub and #rest > 0 then
                            local d = B.need - A.need
                            if d == 0 then for _, j in ipairs(rest) do if st[j] == 0 then open(j) end end progress = true
                            elseif d == #rest then for _, j in ipairs(rest) do st[j] = 2 end progress = true end
                        end
                    end
                    if progress then break end
                end
                if progress then break end
            end
        end
    end
    return known >= goal
end

-- place mines avoiding the first tapped cell (and, when possible, its neighbours); tries for a
-- board that can be cleared without guessing (no_guess), for up to budget seconds
local function placeMines(F, safe, no_guess, budget)
    local deadline = os.clock() + (budget or 0.4)
    repeat
        for i = 1, F.n do F.mine[i] = false end
        local forbidden = { [safe] = true }
        local nb = neighbors(F, safe)
        if F.n - 1 - #nb >= F.d.mines then
            for _, j in ipairs(nb) do forbidden[j] = true end
        end
        local cand = {}
        for i = 1, F.n do if not forbidden[i] then cand[#cand + 1] = i end end
        for k = 1, F.d.mines do
            local pick = math.random(k, #cand)
            cand[k], cand[pick] = cand[pick], cand[k]
            F.mine[cand[k]] = true
        end
        computeAdj(F)
        F.no_guess = no_guess and solvable(F, safe) or nil
    until not no_guess or F.no_guess or os.clock() > deadline
    F.started = true
end

local function checkWin(F)
    if not F.over and F.opened == F.n - F.d.mines then
        F.over, F.won = true, true
        for i = 1, F.n do
            if F.mine[i] then F.state[i] = FLAG end
        end
        F.flags = F.d.mines
    end
end

local function lose(F, idx)
    F.over, F.won, F.hit = true, false, idx
end

-- flood-fill open starting at i (iterative)
local function openCell(F, i)
    if F.state[i] ~= HIDDEN then return end
    if F.mine[i] then
        lose(F, i)
        return
    end
    local stack = { i }
    while #stack > 0 do
        local k = table.remove(stack)
        if F.state[k] == HIDDEN then
            F.state[k] = OPEN
            F.opened = F.opened + 1
            if F.adj[k] == 0 then
                for _, j in ipairs(neighbors(F, k)) do
                    if F.state[j] == HIDDEN then stack[#stack + 1] = j end
                end
            end
        end
    end
end

local function chord(F, i)
    if F.state[i] ~= OPEN or F.adj[i] == 0 then return end
    local nb = neighbors(F, i)
    local fl = 0
    for _, j in ipairs(nb) do if F.state[j] == FLAG then fl = fl + 1 end end
    if fl ~= F.adj[i] then return end
    for _, j in ipairs(nb) do
        if F.state[j] == HIDDEN then
            if F.mine[j] then lose(F, j); return end
            openCell(F, j)
        end
    end
end

-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("mines")
    local diff_i = 1
    local stats = {} -- key -> { played, won }
    local F
    local flag_mode = false

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("diff", diff_i)
            st:saveSetting("stats", stats)
            local mines = {}
            for i = 1, F.n do if F.mine[i] then mines[#mines + 1] = i end end
            st:saveSetting("game", {
                diff = diff_i, mines = mines, state = F.state, started = F.started,
                over = F.over, won = F.won, hit = F.hit, no_guess = F.no_guess,
            })
            st:flush()
        end)
    end

    local function recount()
        F.flags, F.opened = 0, 0
        for i = 1, F.n do
            if F.state[i] == FLAG then F.flags = F.flags + 1 end
            if F.state[i] == OPEN then F.opened = F.opened + 1 end
        end
    end

    local function startNew()
        F = newField(DIFFS[diff_i])
    end

    if st then
        diff_i = st:readSetting("diff") or 1
        if not DIFFS[diff_i] then diff_i = 1 end
        stats = st:readSetting("stats") or {}
        local g = st:readSetting("game")
        if type(g) == "table" and g.diff == diff_i and type(g.state) == "table"
            and #g.state == DIFFS[diff_i].cols * DIFFS[diff_i].rows and not g.over then
            F = newField(DIFFS[diff_i])
            for _, m in ipairs(g.mines or {}) do F.mine[m] = true end
            for i = 1, F.n do F.state[i] = g.state[i] or HIDDEN end
            F.started, F.over, F.won, F.hit = g.started and true or false, false, false, nil
            F.no_guess = g.no_guess and true or nil
            if F.started then computeAdj(F) end
            recount()
        end
    end
    if not F then startNew() end

    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local root, btn_diff, btn_flag

    local function updateStatus()
        local d = F.d
        local t
        if F.over and F.won then
            t = "You win!  " .. d.name .. " cleared"
        elseif F.over then
            t = "BOOM!  Game over"
        else
            t = string.format("Mines left: %d    %s %dx%d", d.mines - F.flags, d.name, d.cols, d.rows)
            if F.no_guess then t = t .. "   no guessing needed" end
            if flag_mode then t = t .. "   [FLAG]" end
        end
        status.set(t)
    end

    local function cellGeom()
        local d = F.d
        local cell = math.floor(math.min(L.board / d.cols, L.board / d.rows))
        local bw, bh = cell * d.cols, cell * d.rows
        return cell, math.floor((L.board - bw) / 2), math.floor((L.board - bh) / 2), bw, bh
    end

    local function drawFlag(bb, x, y, cell)
        local pw = math.max(3, math.floor(cell * 0.06))
        local px = x + math.floor(cell * 0.42)
        local top, bot = y + math.floor(cell * 0.18), y + math.floor(cell * 0.80)
        local KK = package.loaded["ktkit"]
        bb:paintRect(px, top, pw, bot - top, BLACK)
        bb:paintRect(x + math.floor(cell * 0.25), bot - pw, math.floor(cell * 0.50), pw * 2, BLACK)
        local fw, fh = math.floor(cell * 0.38), math.floor(cell * 0.36)
        for i = 0, fh - 1 do
            local w = math.floor(fw * (1 - math.abs(2 * i / fh - 1)) + 0.5)
            if w > 0 then if KK then KK.fill(bb, px + pw, top + i, w, 1, KK.C.red) else bb:paintRect(px + pw, top + i, w, 1, BLACK) end end
        end
    end

    local function drawMine(bb, x, y, cell)
        local cx, cy = x + math.floor(cell / 2), y + math.floor(cell / 2)
        local r = math.floor(cell * 0.24)
        bb:paintCircle(cx, cy, r, BLACK)
        local t = math.max(3, math.floor(cell * 0.05))
        local e = math.floor(cell * 0.36)
        K.line(bb, cx - e, cy, cx + e, cy, t, BLACK)
        K.line(bb, cx, cy - e, cx, cy + e, t, BLACK)
        local d = math.floor(e * 0.7)
        K.line(bb, cx - d, cy - d, cx + d, cy + d, t, BLACK)
        K.line(bb, cx - d, cy + d, cx + d, cy - d, t, BLACK)
        bb:paintRect(cx - math.floor(r * 0.5), cy - math.floor(r * 0.5), math.max(3, math.floor(r * 0.35)), math.max(3, math.floor(r * 0.35)), WHITE)
    end

    local function paint(self, bb, x, y)
        local d = F.d
        local cell, ox, oy, bw, bh = cellGeom()
        local bx, by = x + ox, y + oy
        bb:paintRect(bx - 4, by - 4, bw + 8, bh + 8, BLACK)
        local bev = math.max(3, math.floor(cell * 0.05))
        for i = 1, F.n do
            local r, c = math.floor((i - 1) / d.cols), (i - 1) % d.cols
            local cx, cy = bx + c * cell, by + r * cell
            local s = F.state[i]
            if s == OPEN then
                bb:paintRect(cx, cy, cell, cell, WHITE)
                bb:paintBorder(cx, cy, cell, cell, 1, Blitbuffer.COLOR_GRAY_9)
                if F.mine[i] then
                    drawMine(bb, cx, cy, cell)
                elseif F.adj[i] > 0 then
                    local KK = package.loaded["ktkit"]
                    if KK then
                        local NC = { KK.C.blue, KK.C.green, KK.C.red, KK.C.navy, KK.C.brown, KK.C.teal, KK.BLACK, KK.DARK }
                        KK.drawText(bb, tostring(F.adj[i]), math.floor(cell * 0.62), cx, cy, cell, cell, NC[F.adj[i]], true)
                    else K.drawText(bb, tostring(F.adj[i]), math.floor(cell * 0.62), cx, cy, cell, cell, false, true) end
                end
            else
                -- hidden / flagged: raised grey tile
                local exploded = F.over and not F.won and F.hit == i
                local KK = package.loaded["ktkit"]
                if KK then KK.fill(bb, cx, cy, cell, cell, exploded and KK.C.red or KK.C.lteal)
                else bb:paintRect(cx, cy, cell, cell, exploded and Blitbuffer.COLOR_GRAY_7 or Blitbuffer.COLOR_LIGHT_GRAY) end
                if not exploded then
                    bb:paintRect(cx, cy, cell, bev, WHITE)
                    bb:paintRect(cx, cy, bev, cell, WHITE)
                    bb:paintRect(cx, cy + cell - bev, cell, bev, Blitbuffer.COLOR_GRAY_7)
                    bb:paintRect(cx + cell - bev, cy, bev, cell, Blitbuffer.COLOR_GRAY_7)
                end
                bb:paintBorder(cx, cy, cell, cell, 1, Blitbuffer.COLOR_GRAY_5)
                if F.over and not F.won and F.mine[i] and s ~= FLAG then
                    drawMine(bb, cx, cy, cell)
                elseif s == FLAG then
                    drawFlag(bb, cx, cy, cell)
                    if F.over and not F.won and not F.mine[i] then
                        local t = math.max(4, math.floor(cell * 0.07))
                        local m = math.floor(cell * 0.15)
                        K.line(bb, cx + m, cy + m, cx + cell - m, cy + cell - m, t, BLACK)
                        K.line(bb, cx + m, cy + cell - m, cx + cell - m, cy + m, t, BLACK)
                    end
                end
            end
        end
        if F.over and not F.won and F.hit then
            -- re-draw the mine that exploded on top of its darker tile
            local r, c = math.floor((F.hit - 1) / d.cols), (F.hit - 1) % d.cols
            drawMine(bb, bx + c * cell, by + r * cell, cell)
        end
    end

    local function finishIfOver(was_over)
        if F.over and not was_over then
            local key = F.d.key
            stats[key] = stats[key] or { played = 0, won = 0 }
            stats[key].played = stats[key].played + 1
            if F.won then stats[key].won = stats[key].won + 1 end
        end
    end

    local function hitIndex(x, y)
        local cell, ox, oy = cellGeom()
        local c, r = math.floor((x - ox) / cell), math.floor((y - oy) / cell)
        if x < ox or y < oy or c < 0 or c >= F.d.cols or r < 0 or r >= F.d.rows then return nil end
        return r * F.d.cols + c + 1
    end

    local function toggleFlag(i)
        if F.state[i] == HIDDEN then
            F.state[i] = FLAG; F.flags = F.flags + 1
        elseif F.state[i] == FLAG then
            F.state[i] = HIDDEN; F.flags = F.flags - 1
        end
    end

    local function afterMove(was_over)
        checkWin(F)
        finishIfOver(was_over)
        updateStatus()
        save()
        root:refresh(F.over)
    end

    local function onTap(_, x, y, hold)
        if F.over then return end
        local i = hitIndex(x, y)
        if not i then return end
        local was_over = F.over
        if hold or flag_mode then
            if F.state[i] == OPEN then
                if not hold then chord(F, i) end
            else
                toggleFlag(i)
            end
        else
            if F.state[i] == FLAG then return end
            if F.state[i] == OPEN then
                chord(F, i)
            else
                if not F.started then placeMines(F, i, true) end
                openCell(F, i)
            end
        end
        afterMove(was_over)
    end

    local board = K.board(L.board, L.board, paint,
        function(b, x, y) onTap(b, x, y, false) end,
        function(b, x, y) onTap(b, x, y, true) end)

    local function diffSpecs()
        local specs = {}
        for i, d in ipairs(DIFFS) do
            specs[i] = { text = d.name, invert = (i == diff_i), callback = function()
                if i == diff_i and not F.over and F.started then
                    -- already playing this size: keep the game
                    return
                end
                diff_i = i
                startNew()
                for k, b in ipairs(btn_diff.buttons) do b.frame.invert = (k == diff_i) end
                updateStatus(); save(); root:refresh(true)
            end }
        end
        return specs
    end

    btn_diff = K.row(diffSpecs(), L.W - 2 * L.side, L.btn, L.gap, 38)
    local row2 = K.row({
        { text = "Flag: OFF", callback = function()
            flag_mode = not flag_mode
            K.setBtn(btn_flag, flag_mode and "Flag: ON" or "Flag: OFF", flag_mode)
            updateStatus(); root:refresh()
        end },
        { text = "New Game", callback = function()
            startNew(); updateStatus(); save(); root:refresh(true)
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)
    btn_flag = row2.buttons[1]
    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    root = K.root(L, {
        title = "Minesweeper", status = status, board = board,
        rows = { indent(btn_diff), indent(row2) },
        on_close = on_close,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
