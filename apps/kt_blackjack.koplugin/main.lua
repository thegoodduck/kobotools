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

-- ===== Blackjack (vs dealer) =====
local RANKS = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
local SUITS = { "\226\153\160", "\226\153\165", "\226\153\166", "\226\153\163" } -- spade heart diamond club
local BETS = { 10, 20, 50, 100 }
local START_CHIPS = 500
local MIN_SHOE = 15

local function card_value(rank)
    if rank == 1 then return 11 end
    if rank >= 10 then return 10 end
    return rank
end

-- best total of a hand (aces count 11 unless that busts)
local function hand_value(h)
    local total, aces = 0, 0
    for _, c in ipairs(h) do
        total = total + card_value(c.rank)
        if c.rank == 1 then aces = aces + 1 end
    end
    while total > 21 and aces > 0 do
        total = total - 10
        aces = aces - 1
    end
    return total
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.blackjack = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("blackjack")
    local L = K.layout(2)
    local B = L.board
    local CW, CH, GAP = math.floor(140 * L.u), math.floor(300 * L.u), math.floor(12 * L.u)
    local status = K.status(L.W, L.status, 36)
    local root, hitBtn, standBtn, doubleBtn, dealBtn, betBtn

    local chips, bet, hands, wins = START_CHIPS, BETS[2], 0, 0
    local phase = "idle" -- idle | player | done
    local player, dealer = {}, {}
    local wager, start_chips = 0, START_CHIPS
    local msg = "Press Deal to start"

    local shoe = {}
    local function refill()
        shoe = {}
        for s = 1, 4 do
            for r = 1, 13 do shoe[#shoe + 1] = { rank = r, suit = s } end
        end
        for i = #shoe, 2, -1 do
            local j = math.random(i)
            shoe[i], shoe[j] = shoe[j], shoe[i]
        end
    end
    local function draw()
        if #shoe < MIN_SHOE then refill() end
        return table.remove(shoe)
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("chips", chips)
            st:saveSetting("bet", bet)
            st:saveSetting("hands", hands)
            st:saveSetting("wins", wins)
            st:flush()
        end)
    end

    if st then
        chips = st:readSetting("chips") or START_CHIPS
        hands = st:readSetting("hands") or 0
        wins = st:readSetting("wins") or 0
        local b = st:readSetting("bet")
        for _, v in ipairs(BETS) do if v == b then bet = v end end
    end

    local function updateButtons()
        local inHand = phase == "player"
        K.setBtn(hitBtn, "Hit", inHand)
        K.setBtn(standBtn, "Stand", inHand)
        K.setBtn(doubleBtn, "Double", inHand and #player == 2 and chips >= wager)
        K.setBtn(dealBtn, "Deal", not inHand)
        K.setBtn(betBtn, "Bet " .. bet, false)
    end

    local function updateStatus()
        if phase == "player" then
            status.set(string.format("Chips %d   Wager %d", chips, wager))
        else
            status.set(string.format("Chips %d   Bet %d   Won %d/%d", chips, bet, wins, hands))
        end
        updateButtons()
    end

    -- record the hand result; chips already had the wager taken off at deal time
    local function settle(outcome, label)
        if outcome == "win" then
            chips = chips + 2 * wager
            wins = wins + 1
        elseif outcome == "blackjack" then
            chips = chips + wager + math.floor(wager * 3 / 2)
            wins = wins + 1
        elseif outcome == "push" then
            chips = chips + wager
        end
        hands = hands + 1
        phase = "done"
        local net = chips - start_chips
        local sign = net > 0 and "  +" or (net < 0 and "  " or "")
        msg = label .. sign .. ((net ~= 0) and tostring(net) or "")
        save()
        updateStatus()
        root:refresh(false)
    end

    local function finish()
        local pv, dv = hand_value(player), hand_value(dealer)
        if dv > 21 then
            settle("win", "Dealer busts! You win")
        elseif pv > dv then
            settle("win", "You win")
        elseif pv < dv then
            settle("lose", "Dealer wins")
        else
            settle("push", "Push")
        end
    end

    local function dealerPlay()
        -- dealer hits up to 16 and stands on every 17
        while hand_value(dealer) < 17 do
            dealer[#dealer + 1] = draw()
        end
    end

    local function deal()
        if phase == "player" then return end
        local prefix = ""
        if chips < BETS[1] then
            chips = START_CHIPS
            prefix = "Broke! Chips reset to 500. "
        end
        if bet > chips then bet = BETS[1] end
        wager = math.min(bet, chips)
        start_chips = chips
        chips = chips - wager
        player, dealer = { draw(), draw() }, { draw(), draw() }
        phase = "player"
        local pnat = hand_value(player) == 21
        local dnat = hand_value(dealer) == 21
        if pnat and dnat then
            settle("push", "Both blackjack: push")
        elseif pnat then
            settle("blackjack", "Blackjack!")
        elseif dnat then
            settle("lose", "Dealer blackjack")
        else
            msg = prefix .. "Hit, Stand or Double?"
            save()
            updateStatus()
            root:refresh(true)
        end
    end

    local function hit()
        if phase ~= "player" then return end
        player[#player + 1] = draw()
        if hand_value(player) > 21 then
            settle("lose", "Bust!")
        else
            msg = "Hit, Stand or Double?"
            updateStatus()
            root:refresh(false)
        end
    end

    local function stand()
        if phase ~= "player" then return end
        dealerPlay()
        finish()
    end

    local function double()
        if phase ~= "player" or #player ~= 2 then return end
        if chips < wager then
            msg = "Not enough chips to double"
            root:refresh(false)
            return
        end
        chips = chips - wager
        wager = wager * 2
        player[#player + 1] = draw()
        if hand_value(player) > 21 then
            settle("lose", "Bust after double!")
            return
        end
        dealerPlay()
        finish()
    end

    local function cycleBet()
        if phase == "player" then
            msg = "Finish the hand first"
            root:refresh(false)
            return
        end
        local idx = 1
        for i, v in ipairs(BETS) do if v == bet then idx = i end end
        bet = BETS[idx % #BETS + 1]
        if bet > chips then bet = BETS[1] end
        save()
        updateStatus()
        root:refresh(false)
    end

    -- text helpers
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

    local function centerText(bb, text, px, bold, x, y, w, h)
        local t = tw(text, px, BLACK, bold)
        local s = t:getSize()
        t:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
    end

    -- one card: rank over suit in the corner, big suit in the middle
    local function drawCard(bb, x, y, c, hidden)
        local r = math.floor(14 * L.u)
        bb:paintRoundedRect(x, y, CW, CH, hidden and Blitbuffer.COLOR_GRAY_5 or WHITE, r)
        bb:paintBorder(x, y, CW, CH, math.floor(4 * L.u), BLACK, r)
        if hidden or not c then
            centerText(bb, "?", 100, true, x, y, CW, CH)
            return
        end
        local rank, suit = RANKS[c.rank], SUITS[c.suit]
        local rt = tw(rank, 46, BLACK, true)
        rt:paintTo(bb, x + math.floor(12 * L.u), y + math.floor(8 * L.u))
        local st_ = tw(suit, 40, BLACK, false)
        st_:paintTo(bb, x + math.floor(12 * L.u), y + math.floor(8 * L.u) + rt:getSize().h)
        centerText(bb, suit, 120, false, x, y, CW, CH)
    end

    local function drawRow(bb, bx, by, cards, hideHole)
        local n = #cards
        if n == 0 then return end
        local total = n * CW + (n - 1) * GAP
        local sx = bx + math.floor((B - total) / 2)
        for i, c in ipairs(cards) do
            drawCard(bb, sx + (i - 1) * (CW + GAP), by, c, hideHole and i == 2)
        end
    end

    local function paint(self, bb, bx, by)
        local hideHole = phase == "player"
        local dtext = "Dealer"
        if #dealer > 0 and not hideHole then dtext = "Dealer  " .. hand_value(dealer) end
        centerText(bb, dtext, 46, true, bx, by, B, math.floor(60 * L.u))
        drawRow(bb, bx, by + math.floor(70 * L.u), dealer, hideHole)
        centerText(bb, msg, 40, true, bx, by + math.floor(390 * L.u), B, math.floor(70 * L.u))
        drawRow(bb, bx, by + math.floor(490 * L.u), player, false)
        if #player > 0 then
            centerText(bb, "You  " .. hand_value(player), 46, true, bx,
                by + math.floor(810 * L.u), B, math.floor(60 * L.u))
        end
    end

    local board = K.board(B, B, paint, nil)

    local row1 = K.row({
        { text = "Hit", callback = hit },
        { text = "Stand", callback = stand },
        { text = "Double", callback = double },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)
    local row2 = K.row({
        { text = "Deal", callback = deal },
        { text = "Bet " .. bet, callback = cycleBet },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 36)
    hitBtn, standBtn, doubleBtn = row1.buttons[1], row1.buttons[2], row1.buttons[3]
    dealBtn, betBtn = row2.buttons[1], row2.buttons[2]

    root = K.root(L, {
        title = "Blackjack", status = status, board = board,
        rows = { row1, row2 }, on_close = on_close,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_blackjack", is_doc_only = false }
