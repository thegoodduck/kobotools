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

-- ===== card kit (shared by the solitaire games; keep in sync) =====
local C = {}
C.RANKS = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
C.SUITS = { "\226\153\160", "\226\153\165", "\226\153\166", "\226\153\163" } -- spade heart diamond club
local RED = Blitbuffer.ColorRGB32(190, 0, 0, 255)
local GRAY_B, GRAY_9 = Blitbuffer.COLOR_GRAY_B, Blitbuffer.COLOR_GRAY_9

-- card id = suit * 16 + rank   (suit 1..4, rank 1..13)
function C.mk(s, r) return s * 16 + r end
function C.rank(id) return id % 16 end
function C.suit(id) return (id - id % 16) / 16 end
function C.isRed(id) local s = C.suit(id) return s == 2 or s == 3 end
function C.name(id) return C.RANKS[C.rank(id)] .. C.SUITS[C.suit(id)] end

local ctc = {}
function C.ctext(text, px, red, bold)
    local key = text .. "|" .. px .. "|" .. (red and 1 or 0) .. "|" .. (bold and 1 or 0)
    local tw = ctc[key]
    if not tw then
        local KK = package.loaded["ktkit"]
        if KK and red then
            -- real red suits on the colour screen
            tw = KK.ColorText:new{ text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold, fgcolor = KK.C.red }
        else
            tw = TextWidget:new{
                text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold,
                fgcolor = red and RED or BLACK,
            }
        end
        ctc[key] = tw
    end
    return tw
end

function C.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(78 * u)
    L.status = math.floor(64 * u)
    L.btn = math.floor(104 * u)
    L.gap = math.floor(12 * u)
    L.side = math.floor(20 * u)
    L.bottom = math.floor(16 * u)
    L.boardW = W
    L.boardH = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    return L
end

-- Draw a face-up card. o = { sel=bool, band=px of visible top band, big=bool (large centre suit) }
function C.drawCard(bb, x, y, w, h, id, o)
    o = o or {}
    local u = Screen:getWidth() / 1072
    local r = math.floor(w * 0.08)
    local sel = o.sel
    local KK = package.loaded["ktkit"]
    if KK and sel then KK.rrect(bb, x, y, w, h, KK.C.lyellow, r) else bb:paintRoundedRect(x, y, w, h, sel and GRAY_B or WHITE, r) end
    bb:paintBorder(x, y, w, h, math.floor((sel and 7 or 3) * u + 0.5), BLACK, r)
    local red = C.isRed(id)
    local band = o.band or h
    local px = math.min(math.floor(w * 0.36), math.floor(band * 0.80))
    local t = C.ctext(C.name(id), px, red, true)
    t:paintTo(bb, x + math.floor(w * 0.07), y + math.floor(h * 0.01))
    local ts = t:getSize()
    if o.big and h - ts.h > w * 0.5 then
        local bpx = math.floor(math.min(w * 0.62, (h - ts.h) * 0.62))
        local st = C.ctext(C.SUITS[C.suit(id)], bpx, red, false)
        local ss = st:getSize()
        st:paintTo(bb, x + math.floor((w - ss.w) / 2), y + ts.h + math.floor((h - ts.h - ss.h) / 2))
    end
end

function C.drawBack(bb, x, y, w, h)
    local u = Screen:getWidth() / 1072
    local r = math.floor(w * 0.08)
    local KK = package.loaded["ktkit"]
    if KK then KK.rrect(bb, x, y, w, h, KK.C.blue, r) else bb:paintRoundedRect(x, y, w, h, Blitbuffer.COLOR_GRAY_7, r) end
    bb:paintBorder(x, y, w, h, math.floor(3 * u + 0.5), BLACK, r)
    local m = math.floor(w * 0.12)
    bb:paintBorder(x + m, y + m, w - 2 * m, h - 2 * m, math.floor(3 * u + 0.5), WHITE, math.floor(r / 2))
end

-- Draw a face-down card showing only a thin strip (h = visible height)
function C.drawBackStrip(bb, x, y, w, h)
    local u = Screen:getWidth() / 1072
    local KK = package.loaded["ktkit"]
    if KK then KK.fill(bb, x, y, w, h, KK.C.blue) else bb:paintRect(x, y, w, h, Blitbuffer.COLOR_GRAY_7) end
    bb:paintRect(x, y, math.floor(3 * u + 0.5), h, BLACK)
    bb:paintRect(x + w - math.floor(3 * u + 0.5), y, math.floor(3 * u + 0.5), h, BLACK)
    bb:paintRect(x, y, w, math.floor(3 * u + 0.5), BLACK)
end

-- empty slot outline with an optional label (suit glyph / letter)
function C.drawSlot(bb, x, y, w, h, label, red)
    local u = Screen:getWidth() / 1072
    local r = math.floor(w * 0.08)
    bb:paintBorder(x, y, w, h, math.floor(3 * u + 0.5), GRAY_9, r)
    if label then
        local t = C.ctext(label, math.floor(w * 0.5), false, false)
        local s = t:getSize()
        t:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
    end
end

-- which card of a vertical stack was tapped? n cards, first at `top`, spacing `off`,
-- last card full height `ch`. returns index or nil
function C.stackHit(n, top, off, ch, y)
    if n == 0 then return nil end
    local lasty = top + (n - 1) * off
    if y >= lasty and y < lasty + ch then return n end
    if y < top or y >= lasty then return nil end
    return math.floor((y - top) / off) + 1
end

function C.deepcopy(t)
    if type(t) ~= "table" then return t end
    local r = {}
    for k, v in pairs(t) do r[k] = C.deepcopy(v) end
    return r
end

function C.shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(i)
        t[i], t[j] = t[j], t[i]
    end
end

-- persistent game + multi-level undo history + win stats
function C.session(app, max_hist)
    local S = { st = K.settings(app), hist = {}, stats = {} }
    max_hist = max_hist or 150
    function S:load()
        if not self.st then return nil end
        self.stats = self.st:readSetting("stats")
        if type(self.stats) ~= "table" then self.stats = {} end
        local ok, g = pcall(function() return self.st:readSetting("game") end)
        self.hist = self.st:readSetting("hist")
        if type(self.hist) ~= "table" then self.hist = {} end
        if ok then return g end
    end
    function S:save(g)
        if not self.st then return end
        pcall(function()
            self.st:saveSetting("game", g)
            self.st:saveSetting("hist", self.hist)
            self.st:saveSetting("stats", self.stats)
            self.st:flush()
        end)
    end
    function S:push(g)
        self.hist[#self.hist + 1] = C.deepcopy(g)
        if #self.hist > max_hist then table.remove(self.hist, 1) end
    end
    function S:pop()
        return table.remove(self.hist)
    end
    function S:clear() self.hist = {} end
    function S:stat(key)
        local s = self.stats[key]
        if type(s) ~= "table" then s = {}; self.stats[key] = s end
        if type(s.played) ~= "number" then s.played = 0 end
        if type(s.won) ~= "number" then s.won = 0 end
        return s
    end
    return S
end

-- row of buttons with long-press support helper
-- ===== end card kit =====

-- ===== Golf =====
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local S = C.session("golf")
    local L = C.layout(1)
    local Bw, Bh, u = L.boardW, L.boardH, L.u
    local status = K.status(L.W, L.status, 34)
    local root
    local msg = ""
    local g = S:load()

    local function newGameState()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = C.mk(s, r) end end
        C.shuffle(deck)
        local st = { cols = {}, stock = {}, waste = {}, moves = 0, over = false }
        for c = 1, 7 do
            st.cols[c] = {}
            for _ = 1, 5 do st.cols[c][#st.cols[c] + 1] = table.remove(deck) end
        end
        st.waste[1] = table.remove(deck)
        st.stock = deck
        return st
    end
    -- a saved game (or undo step) from a damaged file is replaced by a new deal instead of breaking the app
    local function okCard(id) return type(id) == "number" and id % 1 == 0 and id >= 16 and id < 80 and id % 16 >= 1 and id % 16 <= 13 end
    local function okPile(p) if type(p) ~= "table" then return false end for _, v in ipairs(p) do if not okCard(v) then return false end end return true end
    local function okGame(t)
        if type(t) ~= "table" or type(t.cols) ~= "table" or not okPile(t.stock) or not okPile(t.waste) then return false end
        if type(t.moves) ~= "number" then return false end
        for c = 1, 7 do if not okPile(t.cols[c]) then return false end end
        return true
    end
    if not okGame(g) then
        g = newGameState()
        S:clear()
    end

    -- geometry
    local colw = math.floor(Bw / 7)
    local CW = colw - math.floor(12 * u)
    local CH = math.floor(CW * 1.4)
    local mx = math.floor((Bw - 7 * colw) / 2)
    local ty = math.floor(10 * u)
    local off = math.min(math.floor(120 * u), math.floor((Bh - 2 * CH - math.floor(110 * u)) / 4))
    local rowY = ty + CH + 4 * off + math.floor(50 * u)
    local function colX(c) return mx + (c - 1) * colw + math.floor((colw - CW) / 2) end
    local stockX = math.floor(Bw / 2) - CW - math.floor(20 * u)
    local wasteX = math.floor(Bw / 2) + math.floor(20 * u)

    -- rules
    local function cardsLeft()
        local n = 0
        for c = 1, 7 do n = n + #g.cols[c] end
        return n
    end
    local function playable(id)
        local t = g.waste[#g.waste]
        if not t then return false end
        return math.abs(C.rank(id) - C.rank(t)) == 1
    end
    local function anyPlayable()
        for c = 1, 7 do
            local col = g.cols[c]
            if #col > 0 and playable(col[#col]) then return true end
        end
        return false
    end

    local function statusText()
        if msg ~= "" then return msg end
        local st = S:stat("all")
        if g.over then
            if cardsLeft() == 0 then return string.format("Cleared! %d moves", g.moves) end
            return string.format("Stuck with %d left", cardsLeft())
        end
        return string.format("Left %d  Stock %d  Won %d/%d", cardsLeft(), #g.stock, st.won, st.played)
    end
    local function refresh(full)
        status.set(statusText())
        root:refresh(full)
    end
    local function afterMove()
        if not g.over then
            if cardsLeft() == 0 then
                g.over = true
                local st = S:stat("all")
                st.played, st.won = st.played + 1, st.won + 1
            elseif #g.stock == 0 and not anyPlayable() then
                g.over = true
                local st = S:stat("all")
                st.played = st.played + 1
            end
        end
        S:save(g)
        refresh(g.over)
    end
    local function commit(f)
        S:push(g)
        f()
        g.moves = g.moves + 1
        afterMove()
    end

    local function playCol(c)
        local col = g.cols[c]
        local id = col[#col]
        commit(function()
            col[#col] = nil
            g.waste[#g.waste + 1] = id
        end)
    end
    local function drawStock()
        if g.over then return end
        if #g.stock == 0 then msg = "Stock is empty" refresh(false) return end
        commit(function() g.waste[#g.waste + 1] = table.remove(g.stock) end)
    end
    local function autoPlay()
        if g.over then return end
        S:push(g)
        local n = 0
        while true do
            local best, bn
            for c = 1, 7 do
                local col = g.cols[c]
                if #col > 0 and playable(col[#col]) and (not bn or #col > bn) then best, bn = c, #col end
            end
            if not best then break end
            local col = g.cols[best]
            g.waste[#g.waste + 1] = col[#col]
            col[#col] = nil
            n = n + 1
        end
        if n == 0 then
            S:pop()
            msg = "No playable cards"
            refresh(false)
        else
            g.moves = g.moves + n
            msg = ""
            afterMove()
        end
    end

    local function undo()
        local snap = S:pop()
        if not okGame(snap) then S:clear() msg = "Nothing to undo" refresh(false) return end
        if g.over and g.moves > 0 then
            -- a finished game was already counted; take the count back
            local st = S:stat("all")
            st.played = math.max(0, st.played - 1)
            if cardsLeft() == 0 then st.won = math.max(0, st.won - 1) end
        end
        g, msg = snap, ""
        S:save(g)
        refresh(false)
    end
    local function newGame()
        if g.moves > 0 and not g.over then
            local st = S:stat("all")
            st.played = st.played + 1
        end
        g = newGameState()
        S:clear()
        msg = ""
        S:save(g)
        refresh(true)
    end

    local function inRect(x, y, rx, ry)
        return x >= rx and x < rx + CW and y >= ry and y < ry + CH
    end
    local function onTap(_, x, y)
        local hadMsg = msg ~= ""
        msg = ""
        if g.over then if hadMsg then refresh(false) end return end
        local c = math.floor((x - mx) / colw) + 1
        if c >= 1 and c <= 7 and y < rowY - math.floor(10 * u) then
            local col = g.cols[c]
            local n = #col
            if n > 0 and y >= ty and y < ty + (n - 1) * off + CH then
                local id = col[n]
                local lasty = ty + (n - 1) * off
                if y >= lasty then
                    if playable(id) then
                        playCol(c)
                    else
                        local t = g.waste[#g.waste]
                        msg = "Needs a card next to " .. C.name(t)
                        refresh(false)
                    end
                else
                    msg = "Only the front card of a column plays"
                    refresh(false)
                end
                return
            end
        end
        if inRect(x, y, stockX, rowY) then
            drawStock()
        elseif hadMsg then
            refresh(false)
        end
    end

    local function paint(self, bb, bx, by)
        for c = 1, 7 do
            local col = g.cols[c]
            local x = bx + colX(c)
            if #col == 0 then C.drawSlot(bb, x, by + ty, CW, CH, nil) end
            for i, id in ipairs(col) do
                local last = i == #col
                C.drawCard(bb, x, by + ty + (i - 1) * off, CW, CH, id, {
                    band = last and math.floor(CH * 0.4) or off, big = last,
                })
            end
        end
        if #g.stock > 0 then
            C.drawBack(bb, bx + stockX, by + rowY, CW, CH)
            K.drawText(bb, tostring(#g.stock), 56, bx + stockX, by + rowY, CW, CH, true, true)
        else
            C.drawSlot(bb, bx + stockX, by + rowY, CW, CH, nil)
        end
        local wt = g.waste[#g.waste]
        if wt then
            C.drawCard(bb, bx + wasteX, by + rowY, CW, CH, wt, { big = true })
        else
            C.drawSlot(bb, bx + wasteX, by + rowY, CW, CH, nil)
        end
        K.drawText(bb, "Stock", 32, bx + stockX, by + rowY + CH + math.floor(6 * u), CW, math.floor(44 * u), false, false)
        K.drawText(bb, "Waste", 32, bx + wasteX, by + rowY + CH + math.floor(6 * u),
            CW, math.floor(44 * u), false, false)
    end

    local board = K.board(Bw, Bh, paint, onTap)
    local row = K.row({
        { text = "New", callback = newGame },
        { text = "Undo", callback = undo },
        { text = "Draw", callback = drawStock },
        { text = "Auto", callback = autoPlay },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)

    root = K.root(L, { title = "Golf", status = status, board = board, rows = { row }, on_close = on_close })
    status.set(statusText())
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
