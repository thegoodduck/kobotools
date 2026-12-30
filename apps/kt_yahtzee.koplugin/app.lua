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

-- ===== Yahtzee (solo) =====
-- ENGINE START
local TURNS = 13
local FACE = { ones = 1, twos = 2, threes = 3, fours = 4, fives = 5, sixes = 6 }

-- scorecard rows: left column (upper section) and right column (lower section)
local LEFT = {
    { key = "ones", label = "Ones" }, { key = "twos", label = "Twos" },
    { key = "threes", label = "Threes" }, { key = "fours", label = "Fours" },
    { key = "fives", label = "Fives" }, { key = "sixes", label = "Sixes" },
    { key = "usum", label = "Upper sum" }, { key = "bonus", label = "Bonus 63+" },
}
local RIGHT = {
    { key = "three", label = "3 of a kind" }, { key = "four", label = "4 of a kind" },
    { key = "full", label = "Full house" }, { key = "small", label = "Sm straight" },
    { key = "large", label = "Lg straight" }, { key = "yahtzee", label = "Yahtzee" },
    { key = "chance", label = "Chance" }, { key = "total", label = "TOTAL" },
}

-- pip positions on a 3x3 grid (1..9, row-major) for each face
local PIPS = { [1] = { 5 }, [2] = { 1, 9 }, [3] = { 1, 5, 9 }, [4] = { 1, 3, 7, 9 },
    [5] = { 1, 3, 5, 7, 9 }, [6] = { 1, 3, 4, 6, 7, 9 } }
local PIP_X = { 0.27, 0.5, 0.73 }

local UPPER = { "ones", "twos", "threes", "fours", "fives", "sixes" }
local LOWER = { "three", "four", "full", "small", "large", "yahtzee", "chance" }
local function isYahtzee(v)
    return v[1] >= 1 and v[1] == v[2] and v[1] == v[3] and v[1] == v[4] and v[1] == v[5]
end
-- the Joker rule: a Yahtzee rolled after the Yahtzee box is filled (with 50 or 0)
local function joker(v, sc)
    return sc ~= nil and sc.yahtzee ~= nil and isYahtzee(v)
end

-- score for category `key` with dice values v[1..5]; sc (the scorecard) turns on the Joker rule
local function compute(key, v, sc)
    if joker(v, sc) then
        if key == "full" then return 25 elseif key == "small" then return 30 elseif key == "large" then return 40 end
    end
    local cnt, sum = { 0, 0, 0, 0, 0, 0 }, 0
    for i = 1, 5 do
        cnt[v[i]] = cnt[v[i]] + 1
        sum = sum + v[i]
    end
    if FACE[key] then return cnt[FACE[key]] * FACE[key] end
    if key == "three" or key == "four" then
        local need = (key == "three") and 3 or 4
        for f = 1, 6 do if cnt[f] >= need then return sum end end
        return 0
    elseif key == "full" then
        local has3, has2 = false, false
        for f = 1, 6 do
            if cnt[f] == 3 then has3 = true end
            if cnt[f] == 2 then has2 = true end
        end
        return (has3 and has2) and 25 or 0
    elseif key == "small" then
        for s = 1, 3 do
            if cnt[s] > 0 and cnt[s + 1] > 0 and cnt[s + 2] > 0 and cnt[s + 3] > 0 then return 30 end
        end
        return 0
    elseif key == "large" then
        -- five different faces in a row: 1-2-3-4-5 or 2-3-4-5-6
        for s = 1, 2 do
            local ok = true
            for f = s, s + 4 do if cnt[f] ~= 1 then ok = false end end
            if ok then return 40 end
        end
        return 0
    elseif key == "yahtzee" then
        for f = 1, 6 do if cnt[f] == 5 then return 50 end end
        return 0
    elseif key == "chance" then
        return sum
    end
    return 0
end

-- may box `key` take these dice? Under the Joker rule (official, "forced"): the matching upper box
-- if it is open, else any open lower box, else any open upper box.
local function canScore(key, v, sc)
    if sc[key] ~= nil then return false end
    if not joker(v, sc) then return true end
    local up = UPPER[v[1]]
    if sc[up] == nil then return key == up end
    for _, k in ipairs(LOWER) do
        if sc[k] == nil then return not FACE[key] end
    end
    return true
end

-- 100 bonus points for each extra Yahtzee once the Yahtzee box holds 50
local function yahtzeeBonus(v, sc)
    return (isYahtzee(v) and sc.yahtzee == 50) and 100 or 0
end
-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("yahtzee")
    local L = K.layout(1)
    local B = L.board
    local DIE = math.floor(160 * L.u)
    local DICE_H = math.floor(215 * L.u)
    local DIE_TOP = math.floor(18 * L.u)
    local status = K.status(L.W, L.status, 36)
    local root, rollBtn

    local vals, held = { 0, 0, 0, 0, 0 }, { false, false, false, false, false }
    local rolls_left, turn, rolled, over = 3, 1, false, false
    local scores = {}
    local high, games = 0, 0
    local final, new_high = nil, false

    -- grand total, upper sum, upper bonus
    local function totals()
        local usum, lower = 0, 0
        for _, r in ipairs(LEFT) do
            if FACE[r.key] and scores[r.key] then usum = usum + scores[r.key] end
        end
        local bonus = usum >= 63 and 35 or 0
        for _, r in ipairs(RIGHT) do
            if r.key ~= "total" and scores[r.key] then lower = lower + scores[r.key] end
        end
        lower = lower + (tonumber(scores.ybonus) or 0)
        return usum + bonus + lower, usum, bonus
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("high", high)
            st:saveSetting("games", games)
            st:flush()
        end)
    end

    local function newTurnDice()
        for i = 1, 5 do vals[i] = 0; held[i] = false end
        rolls_left, rolled = 3, false
    end

    local function resetGame()
        scores = {}
        turn = 1
        over = false
        final, new_high = nil, false
        newTurnDice()
    end

    if st then
        high = st:readSetting("high") or 0
        games = st:readSetting("games") or 0
    end
    resetGame()
    -- resume an unfinished game
    local sv = st and st:readSetting("game")
    if type(sv) == "table" and type(sv.vals) == "table" and #sv.vals == 5 and type(sv.scores) == "table" then
        for i = 1, 5 do vals[i] = tonumber(sv.vals[i]) or 0; held[i] = sv.held and sv.held[i] == true or false end
        rolls_left, turn, rolled, scores = tonumber(sv.rolls_left) or 3, tonumber(sv.turn) or 1, sv.rolled == true, sv.scores
    end
    local function saveGame()
        if not st then return end
        pcall(function()
            if over then st:delSetting("game")
            else st:saveSetting("game", { vals = vals, held = held, rolls_left = rolls_left, turn = turn, rolled = rolled, scores = scores }) end
            st:flush()
        end)
    end

    local function updateStatus()
        local t = totals()
        if over then
            status.set(string.format("Game over! Score %d   High %d%s", final, high,
                new_high and "  NEW HIGH" or ""))
        elseif not rolled then
            status.set(string.format("Turn %d/%d   Score %d   High %d", turn, TURNS, t, high))
        else
            status.set(string.format("Turn %d/%d   Rolls left %d   Score %d", turn, TURNS, rolls_left, t))
        end
        saveGame()
        local label = over and "Roll" or string.format("Roll (%d)", rolls_left)
        K.setBtn(rollBtn, label, (not over) and rolls_left > 0)
    end

    local function roll()
        if over then return end
        if rolls_left <= 0 then
            status.set("No rolls left: tap a box to score")
            return
        end
        for i = 1, 5 do
            if not held[i] then vals[i] = math.random(6) end
        end
        rolls_left = rolls_left - 1
        rolled = true
        updateStatus()
        root:refresh(false)
    end

    local function scoreRow(key)
        if over then return end
        if not rolled then
            status.set("Roll the dice first")
            return
        end
        if scores[key] ~= nil then return end
        if not canScore(key, vals, scores) then
            status.set(FACE[key] and "Joker: score this Yahtzee in a lower box" or ("Joker: score this Yahtzee in " .. UPPER[vals[1]]:gsub("^%l", string.upper)))
            return
        end
        local extra = yahtzeeBonus(vals, scores)
        scores[key] = compute(key, vals, scores)
        if extra > 0 then scores.ybonus = (tonumber(scores.ybonus) or 0) + extra end
        turn = turn + 1
        if turn > TURNS then
            over = true
            games = games + 1
            final = totals()
            new_high = final > high
            if new_high then high = final end
            newTurnDice()
            save()
            updateStatus()
            root:refresh(true)
            return
        end
        newTurnDice()
        save()
        updateStatus()
        root:refresh(false)
    end

    -- board-relative geometry
    local function dieX(i)
        local gap = math.floor((B - 5 * DIE) / 6)
        return gap + (i - 1) * (DIE + gap)
    end

    local function cellRect(col, row)
        local rowH = math.floor((B - DICE_H) / 8)
        local colW = math.floor(B / 2)
        return col * colW, DICE_H + row * rowH, colW, rowH
    end

    local textCache = {}
    local function tw(text, px, color, bold)
        local key = text .. "|" .. px .. "|" .. tostring(color) .. "|" .. tostring(bold)
        local t = textCache[key]
        if not t then
            t = TextWidget:new{ text = text, face = Font:getFace("cfont", K.fs(px)),
                bold = bold, fgcolor = color }
            textCache[key] = t
        end
        return t
    end

    local function paintDie(bb, bx, by, i)
        local x, y = bx + dieX(i), by + DIE_TOP
        local v = vals[i]
        local isHeld = held[i]
        local radius = math.floor(18 * L.u)
        local KK = package.loaded["ktkit"]
        if KK then KK.rrect(bb, x, y, DIE, DIE, isHeld and KK.C.red or WHITE, radius) else bb:paintRoundedRect(x, y, DIE, DIE, isHeld and BLACK or WHITE, radius) end
        bb:paintBorder(x, y, DIE, DIE, math.floor(5 * L.u), BLACK, radius)
        if v == 0 then
            K.drawText(bb, "?", 60, x, y, DIE, DIE, false, true)
            return
        end
        local fg = isHeld and WHITE or BLACK
        local pr = math.floor(DIE * 0.085)
        for _, p in ipairs(PIPS[v]) do
            local r, c = math.floor((p - 1) / 3), (p - 1) % 3
            if KK then KK.circle(bb, x + math.floor(DIE * PIP_X[c + 1]), y + math.floor(DIE * PIP_X[r + 1]), pr, isHeld and WHITE or KK.C.navy)
            else bb:paintCircle(x + math.floor(DIE * PIP_X[c + 1]), y + math.floor(DIE * PIP_X[r + 1]), pr, fg) end
        end
    end

    local function paint(self, bb, bx, by)
        for i = 1, 5 do paintDie(bb, bx, by, i) end
        local pad = math.floor(18 * L.u)
        for ci, rows in ipairs({ LEFT, RIGHT }) do
            for ri, r in ipairs(rows) do
                local cx, cy, cw, ch = cellRect(ci - 1, ri - 1)
                local x, y = bx + cx, by + cy
                bb:paintRect(x, y, cw, ch, WHITE)
                bb:paintBorder(x, y, cw, ch, 2, BLACK)
                local lt = tw(r.label, 30, BLACK, r.key == "total")
                local ls = lt:getSize()
                lt:paintTo(bb, x + pad, y + math.floor((ch - ls.h) / 2))
                local val, vcolor, vbold = nil, BLACK, true
                if r.key == "usum" then
                    local _, usum = totals()
                    val = tostring(usum)
                elseif r.key == "bonus" then
                    local _, usum, bonus = totals()
                    val = bonus > 0 and "35" or (usum .. "/63")
                elseif r.key == "total" then
                    val = tostring((totals()))
                elseif r.key == "yahtzee" and scores.yahtzee ~= nil and (tonumber(scores.ybonus) or 0) > 0 then
                    val = scores.yahtzee .. "+" .. scores.ybonus
                elseif scores[r.key] ~= nil then
                    val = tostring(scores[r.key])
                elseif rolled and not over and canScore(r.key, vals, scores) then
                    -- preview of what this box would score with the dice on the table
                    val = tostring(compute(r.key, vals, scores))
                    vcolor = Blitbuffer.COLOR_GRAY_7
                    vbold = false
                end
                if val then
                    local vt = tw(val, 34, vcolor, vbold)
                    local vs = vt:getSize()
                    vt:paintTo(bb, x + cw - pad - vs.w, y + math.floor((ch - vs.h) / 2))
                end
            end
        end
    end

    local function onTap(_, bx, by)
        if by < DICE_H then
            if not rolled or over then return end
            for i = 1, 5 do
                local x = dieX(i)
                if bx >= x and bx < x + DIE and by >= DIE_TOP and by < DIE_TOP + DIE then
                    held[i] = not held[i]
                    root:refresh(false)
                    return
                end
            end
            return
        end
        local col = (bx < math.floor(B / 2)) and 0 or 1
        local rows = (col == 0) and LEFT or RIGHT
        local rowH = math.floor((B - DICE_H) / 8)
        local r = rows[math.floor((by - DICE_H) / rowH) + 1]
        if not r or r.key == "usum" or r.key == "bonus" or r.key == "total" then return end
        scoreRow(r.key)
    end

    local board = K.board(B, B, paint, onTap)

    local row = K.row({
        { text = "Roll", callback = roll },
        { text = "New Game", callback = function()
            resetGame()
            updateStatus()
            root:refresh(true)
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)
    rollBtn = row.buttons[1]

    root = K.root(L, {
        title = "Yahtzee", status = status, board = board,
        rows = { row }, on_close = on_close,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
