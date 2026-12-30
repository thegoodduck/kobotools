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
            background = Blitbuffer.ColorRGB32(242, 230, 216, 0xFF),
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
        background = Blitbuffer.ColorRGB32(139, 80, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Math Drill =====
-- ENGINE START
local ROUND = 20
local OPS = {
    { k = "+", name = "Addition", sym = "+" },
    { k = "-", name = "Subtraction", sym = "−" },
    { k = "*", name = "Multiplication", sym = "×" },
    { k = "/", name = "Division", sym = "÷" },
}
-- operand ranges per level (integer results only, subtraction never negative)
local LEVELS = {
    { add = { 1, 50 }, mulA = { 2, 10 }, mulB = { 2, 10 }, divB = { 2, 10 }, divQ = { 2, 10 } },
    { add = { 10, 200 }, mulA = { 6, 15 }, mulB = { 6, 15 }, divB = { 3, 15 }, divQ = { 5, 30 } },
    { add = { 100, 999 }, mulA = { 11, 99 }, mulB = { 3, 12 }, divB = { 6, 25 }, divQ = { 10, 99 } },
}

local function rnd(r) return math.random(r[1], r[2]) end

local function gen(op, lvl)
    local L = LEVELS[lvl]
    local a, b, ans
    if op == 1 then
        a, b = rnd(L.add), rnd(L.add); ans = a + b
    elseif op == 2 then
        a, b = rnd(L.add), rnd(L.add)
        if b > a then a, b = b, a end
        ans = a - b
    elseif op == 3 then
        a, b = rnd(L.mulA), rnd(L.mulB); ans = a * b
    else
        b, ans = rnd(L.divB), rnd(L.divQ); a = b * ans
    end
    return { a = a, b = b, ans = ans, sym = OPS[op].sym }
end

-- next question, never the same as the one just asked (a repeat came up about 1 in 80 at level 1)
local function nextQ(op, lvl, prev)
    local q
    for _ = 1, 8 do
        q = gen(op, lvl)
        if not prev or q.a ~= prev.a or q.b ~= prev.b then break end
    end
    return q
end
-- ENGINE END

local function fmtTime(s)
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("mathdrill")
    local S = { op = 1, lvl = 1, bests = {} }
    if st then
        pcall(function()
            local op, lvl, bests = st:readSetting("op"), st:readSetting("lvl"), st:readSetting("bests")
            if type(op) == "number" and op >= 1 and op <= 4 then S.op = op end
            if type(lvl) == "number" and lvl >= 1 and lvl <= 3 then S.lvl = lvl end
            if type(bests) == "table" then S.bests = bests end
        end)
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("op", S.op)
            st:saveSetting("lvl", S.lvl)
            st:saveSetting("bests", S.bests)
            st:flush()
        end)
    end
    local function bestKey(op, lvl) return OPS[op].k .. lvl end

    local L = K.layout(4)
    local W = L.W
    local cur

    local function show(root, mode)
        if cur and cur ~= root then UIManager:close(cur) end
        cur = root
        UIManager:show(root)
        root:refresh(mode ~= "ui")
    end
    local function quit()
        if cur then UIManager:close(cur) end
        cur = nil
        on_close()
    end
    local function boardH(nrows)
        return L.H - L.header - L.status - L.gap - nrows * (L.btn + L.gap) - L.bottom
    end
    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local function singleRow(text, cb, px)
        return indent(K.row({ { text = text, callback = cb } }, W - 2 * L.side, L.btn, L.gap, px or 36))
    end

    local buildMenu, startRound, buildResult

    -- ---- menu ----
    buildMenu = function()
        local status = K.status(W, L.status, 34)
        status.set("Pick an operation and a level")
        local bh = boardH(4)
        local lines = {}
        local lvlInfo = ({
            "Level 1: numbers up to 50 (tables 2-10)",
            "Level 2: numbers up to 200 (tables 6-15)",
            "Level 3: numbers up to 999 (2-digit x 3-12)",
        })[S.lvl]
        local head = TextWidget:new{ text = lvlInfo, face = Font:getFace("cfont", K.fs(30)), max_width = W - 2 * L.side }
        local rowH = math.floor((bh - 60 * L.u) / 4)
        for i, op in ipairs(OPS) do
            local b = S.bests[bestKey(i, S.lvl)]
            local t
            if b then
                t = string.format("%s  %s    best %d/%d in %s", op.sym, op.name, b.score, ROUND, fmtTime(b.secs))
            else
                t = string.format("%s  %s    no best yet", op.sym, op.name)
            end
            lines[i] = TextWidget:new{ text = t, face = Font:getFace("cfont", K.fs(36)), max_width = W - 2 * L.side }
        end
        local board = K.board(W, bh, function(self, bb, x, y)
            head:paintTo(bb, x + L.side, y + math.floor(10 * L.u))
            for i, tw in ipairs(lines) do
                local ty = y + math.floor(60 * L.u) + (i - 1) * rowH + math.floor((rowH - tw:getSize().h) / 2)
                tw:paintTo(bb, x + L.side, ty)
            end
        end)

        local opBtns, lvlBtns = {}, {}
        local root
        local opRow = K.row({
            { text = OPS[1].sym, invert = S.op == 1, callback = function() S.op = 1; save(); show(buildMenu(), "ui") end },
            { text = OPS[2].sym, invert = S.op == 2, callback = function() S.op = 2; save(); show(buildMenu(), "ui") end },
            { text = OPS[3].sym, invert = S.op == 3, callback = function() S.op = 3; save(); show(buildMenu(), "ui") end },
            { text = OPS[4].sym, invert = S.op == 4, callback = function() S.op = 4; save(); show(buildMenu(), "ui") end },
        }, W - 2 * L.side, L.btn, L.gap, 72)
        local lvlRow = K.row({
            { text = "Level 1", invert = S.lvl == 1, callback = function() S.lvl = 1; save(); show(buildMenu(), "ui") end },
            { text = "Level 2", invert = S.lvl == 2, callback = function() S.lvl = 2; save(); show(buildMenu(), "ui") end },
            { text = "Level 3", invert = S.lvl == 3, callback = function() S.lvl = 3; save(); show(buildMenu(), "ui") end },
        }, W - 2 * L.side, L.btn, L.gap, 36)
        root = K.root(L, {
            title = "Math Drill", status = status, board = board,
            rows = {
                indent(opRow),
                indent(lvlRow),
                singleRow(ROUND .. " questions - start", function() startRound() end, 40),
                singleRow("Exit", function() root:exit() end),
            },
            on_close = on_close,
        })
        return root
    end

    -- ---- round ----
    startRound = function()
        local R = {
            op = S.op, lvl = S.lvl, idx = 0, correct = 0, results = {},
            feedback = "", input = "", started = os.time(), done = false,
        }
        R.q = gen(R.op, R.lvl)
        local bh = boardH(5)
        local qtw = TextWidget:new{ text = "", face = Font:getFace("cfont", K.fs(120)), bold = true }
        local atw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(96)), bold = true }
        local ftw = TextWidget:new{ text = "", face = Font:getFace("cfont", K.fs(34)), max_width = W - 2 * L.side }
        local sq = math.floor((W - 2 * L.side - (ROUND - 1) * 6) / ROUND)
        local status = K.status(W, L.status, 34)
        local function updateStatus()
            status.set(string.format("Question %d of %d   -   score %d", math.min(R.idx + 1, ROUND), ROUND, R.correct))
        end
        updateStatus()

        local board = K.board(W, bh, function(self, bb, x, y)
            -- progress strip, one square per question
            for i = 1, ROUND do
                local sx = x + L.side + (i - 1) * (sq + 6)
                local r = R.results[i]
                if r == true then
                    bb:paintRect(sx, y + 20, sq, sq, Blitbuffer.COLOR_BLACK)
                elseif r == false then
                    bb:paintRect(sx, y + 20, sq, sq, Blitbuffer.COLOR_GRAY_9)
                else
                    bb:paintBorder(sx, y + 20, sq, sq, 2, Blitbuffer.COLOR_GRAY_5)
                end
            end
            -- question
            if not R.done then
                qtw:setText(string.format("%d %s %d =", R.q.a, R.q.sym, R.q.b))
                local s = qtw:getSize()
                qtw:paintTo(bb, x + math.floor((W - s.w) / 2), y + 110)
                -- answer box
                local bw2, bh2 = math.floor(460 * L.u), math.floor(140 * L.u)
                local bx2, by2 = x + math.floor((W - bw2) / 2), y + 290
                bb:paintBorder(bx2, by2, bw2, bh2, 4, Blitbuffer.COLOR_BLACK)
                atw:setText(R.input == "" and "_" or R.input)
                local as = atw:getSize()
                atw:paintTo(bb, bx2 + math.floor((bw2 - as.w) / 2), by2 + math.floor((bh2 - as.h) / 2))
            end
            -- feedback about the previous answer
            if R.feedback ~= "" then
                ftw:setText(R.feedback)
                local fs = ftw:getSize()
                ftw:paintTo(bb, x + math.floor((W - fs.w) / 2), y + 470)
            end
        end)

        local function finish()
            R.done = true
            local secs = os.time() - R.started
            local key = bestKey(R.op, R.lvl)
            local b = S.bests[key]
            local newBest = not b or R.correct > b.score or (R.correct == b.score and secs < b.secs)
            if newBest then S.bests[key] = { score = R.correct, secs = secs } end
            R.secs, R.newBest, R.bestNow = secs, newBest, S.bests[key]
            save()
            show(buildResult(R), "full")
        end

        local function submit()
            if R.done or R.input == "" then return end
            local v = tonumber(R.input)
            local ok = v == R.q.ans
            if ok then R.correct = R.correct + 1 end
            R.idx = R.idx + 1
            R.results[R.idx] = ok
            local eq = string.format("%d %s %d = %d", R.q.a, R.q.sym, R.q.b, R.q.ans)
            if ok then
                R.feedback = "Correct: " .. eq
            else
                R.feedback = "Wrong: " .. eq .. "  (you said " .. R.input .. ")"
            end
            R.input = ""
            if R.idx >= ROUND then
                finish()
                return
            end
            R.q = nextQ(R.op, R.lvl, R.q)
            updateStatus()
            R.root:refresh()
        end

        local function press(d)
            if R.done then return end
            if d == "Del" then
                R.input = R.input:sub(1, -2)
            elseif d == "OK" then
                submit()
                return
            elseif #R.input < 6 then
                R.input = R.input .. d
            end
            R.root:refresh()
        end

        local function key(d)
            return { text = d, callback = function() press(d) end }
        end
        local pad = {
            K.row({ key("7"), key("8"), key("9") }, W - 2 * L.side, L.btn, L.gap, 48),
            K.row({ key("4"), key("5"), key("6") }, W - 2 * L.side, L.btn, L.gap, 48),
            K.row({ key("1"), key("2"), key("3") }, W - 2 * L.side, L.btn, L.gap, 48),
            K.row({ key("Del"), key("0"), key("OK") }, W - 2 * L.side, L.btn, L.gap, 40),
        }
        local rows = {}
        for _, r in ipairs(pad) do rows[#rows + 1] = indent(r) end
        rows[#rows + 1] = indent(K.row({
            { text = "Menu", callback = function() show(buildMenu(), "full") end },
            { text = "Exit", callback = function() R.root:exit() end },
        }, W - 2 * L.side, L.btn, L.gap, 34))

        R.root = K.root(L, { title = "Math Drill", status = status, board = board, rows = rows, on_close = on_close })
        show(R.root, "full")
    end

    -- ---- result ----
    buildResult = function(R)
        local status = K.status(W, L.status, 34)
        status.set(string.format("%s  -  %s  -  finished", OPS[R.op].name, "Level " .. R.lvl))
        local bh = boardH(2)
        local lines = {
            string.format("Score  %d / %d", R.correct, ROUND),
            "Time  " .. fmtTime(R.secs),
            R.newBest and "New best!" or string.format("Best  %d / %d in %s", R.bestNow.score, ROUND, fmtTime(R.bestNow.secs)),
        }
        local tws = {}
        for i, t in ipairs(lines) do
            tws[i] = TextWidget:new{ text = t, face = Font:getFace("cfont", K.fs(i == 1 and 84 or 52)), bold = i == 1 }
        end
        local board = K.board(W, bh, function(self, bb, x, y)
            local top = y + math.floor(bh * 0.12)
            for i, tw in ipairs(tws) do
                local s = tw:getSize()
                tw:paintTo(bb, x + math.floor((W - s.w) / 2), top)
                top = top + s.h + math.floor(40 * L.u)
            end
        end)
        local root
        root = K.root(L, {
            title = "Math Drill", status = status, board = board,
            rows = {
                indent(K.row({
                    { text = "Again", callback = function() startRound() end },
                    { text = "Menu", callback = function() show(buildMenu(), "full") end },
                }, W - 2 * L.side, L.btn, L.gap, 36)),
                singleRow("Exit", function() root:exit() end),
            },
            on_close = on_close,
        })
        return root
    end

    show(buildMenu(), "full")
end

return __kt_app
