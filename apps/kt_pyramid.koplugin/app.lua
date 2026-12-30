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

-- ===== Pyramid =====
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local S = C.session("pyramid")
    local L = C.layout(1)
    local Bw, Bh, u = L.boardW, L.boardH, L.u
    local status = K.status(L.W, L.status, 34)
    local root
    local sel, msg = nil, "" -- sel = { kind = "p", idx = n } | { kind = "w" }
    local g = S:load()

    local function idxOf(r, i) return r * (r - 1) / 2 + i end
    local function newGameState()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = C.mk(s, r) end end
        C.shuffle(deck)
        local st = { pyr = {}, stock = {}, waste = {}, recycles = 2, removed = 0, moves = 0, over = false }
        for i = 1, 28 do st.pyr[i] = table.remove(deck) end
        st.stock = deck
        return st
    end
    -- a saved game (or undo step) from a damaged file is replaced by a new deal instead of breaking the app
    local function okCard(id) return type(id) == "number" and id % 1 == 0 and id >= 16 and id < 80 and id % 16 >= 1 and id % 16 <= 13 end
    local function okPile(p) if type(p) ~= "table" then return false end for _, v in ipairs(p) do if not okCard(v) then return false end end return true end
    local function okGame(t)
        if type(t) ~= "table" or type(t.pyr) ~= "table" or not okPile(t.stock) or not okPile(t.waste) then return false end
        if type(t.recycles) ~= "number" or type(t.removed) ~= "number" or type(t.moves) ~= "number" then return false end
        for i = 1, 28 do if t.pyr[i] ~= 0 and not okCard(t.pyr[i]) then return false end end
        return true
    end
    if not okGame(g) then
        g = newGameState()
        S:clear()
    end

    -- geometry
    local CW = math.floor(138 * u)
    local CH = math.floor(CW * 1.4)
    local stepx = math.floor(148 * u)
    local vs = math.min(math.floor(124 * u), math.floor((Bh - 2 * CH - math.floor(60 * u)) / 6))
    local topY = math.floor(6 * u)
    local rowY = topY + 6 * vs + CH + math.floor(36 * u) -- stock / waste row
    local function cardPos(r, i)
        local cx = Bw / 2 + (i - (r + 1) / 2) * stepx
        return math.floor(cx - CW / 2), topY + (r - 1) * vs
    end
    local stockX = math.floor(40 * u)
    local wasteX = stockX + CW + math.floor(30 * u)

    -- rules
    local function value(id) return C.rank(id) end
    local function isFree(r, i)
        if g.pyr[idxOf(r, i)] == 0 then return false end
        if r == 7 then return true end
        return g.pyr[idxOf(r + 1, i)] == 0 and g.pyr[idxOf(r + 1, i + 1)] == 0
    end
    local function wasteTop() return g.waste[#g.waste] end
    local function cardOf(s)
        if s.kind == "w" then return wasteTop() end
        return g.pyr[s.idx]
    end
    -- cards still in the pyramid (read from it: waste cards paired away are not pyramid cards)
    local function pyrLeft()
        local n = 0
        for i = 1, 28 do if g.pyr[i] ~= 0 then n = n + 1 end end
        return n
    end
    local function removeCard(s)
        if s.kind == "w" then
            g.waste[#g.waste] = nil
        else
            g.pyr[s.idx] = 0
        end
        g.removed = 28 - pyrLeft()
    end
    -- all exposed cards as selection descriptors
    local function exposed()
        local list = {}
        for r = 1, 7 do
            for i = 1, r do
                if isFree(r, i) then list[#list + 1] = { kind = "p", idx = idxOf(r, i) } end
            end
        end
        if wasteTop() then list[#list + 1] = { kind = "w" } end
        return list
    end
    local function anyMove()
        local e = exposed()
        for a = 1, #e do
            local va = value(cardOf(e[a]))
            if va == 13 then return true end
            for b = a + 1, #e do
                if va + value(cardOf(e[b])) == 13 then return true end
            end
        end
        return false
    end
    local function deadlocked()
        if g.over then return false end
        if #g.stock > 0 then return false end
        if g.recycles > 0 and #g.waste > 1 then return false end
        return not anyMove()
    end

    local function statusText()
        if msg ~= "" then return msg end
        if g.over then return string.format("Pyramid cleared! %d moves", g.moves) end
        if deadlocked() then return "No moves left - Undo or New" end
        local st = S:stat("all")
        return string.format("Left %d  Stock %d  Redeals %d  Won %d/%d", pyrLeft(), #g.stock, g.recycles, st.won, st.played)
    end
    local function refresh(full)
        status.set(statusText())
        root:refresh(full)
    end
    local function afterMove()
        sel = nil
        if pyrLeft() == 0 and not g.over then
            g.over = true
            local st = S:stat("all")
            st.played, st.won = st.played + 1, st.won + 1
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

    local function drawStock()
        if g.over then return end
        if #g.stock > 0 then
            commit(function() g.waste[#g.waste + 1] = table.remove(g.stock) end)
        elseif g.recycles > 0 and #g.waste > 0 then
            commit(function()
                for i = #g.waste, 1, -1 do g.stock[#g.stock + 1] = g.waste[i] end
                g.waste = {}
                g.recycles = g.recycles - 1
            end)
        else
            msg = "No more cards to draw"
            sel = nil
            refresh(false)
        end
    end

    local function tapTarget(s)
        local id = cardOf(s)
        if not id then return end
        if value(id) == 13 then
            commit(function() removeCard(s) end)
            return
        end
        if sel then
            if sel.kind == s.kind and sel.idx == s.idx then
                sel = nil
                refresh(false)
                return
            end
            if value(cardOf(sel)) + value(id) == 13 then
                local a, b = sel, s
                commit(function() removeCard(a) removeCard(b) end)
                return
            end
        end
        sel = s
        refresh(false)
    end

    local function autoMove()
        if g.over then return end
        S:push(g)
        local n = 0
        local progress = true
        while progress do
            progress = false
            local cnt = {}
            for i = 1, 28 do if g.pyr[i] ~= 0 then cnt[value(g.pyr[i])] = (cnt[value(g.pyr[i])] or 0) + 1 end end
            for _, id in ipairs(g.stock) do cnt[value(id)] = (cnt[value(id)] or 0) + 1 end
            for _, id in ipairs(g.waste) do cnt[value(id)] = (cnt[value(id)] or 0) + 1 end
            local e = exposed()
            for a = 1, #e do
                local va = value(cardOf(e[a]))
                if va == 13 then
                    removeCard(e[a]); n = n + 1; progress = true
                    break
                end
                for b = a + 1, #e do
                    local vb = value(cardOf(e[b]))
                    if va + vb == 13 and cnt[va] == 1 and cnt[vb] == 1 then
                        -- remove waste last so indices stay valid (pyramid removal only zeroes entries)
                        removeCard(e[a]); removeCard(e[b]); n = n + 2; progress = true
                        break
                    end
                end
                if progress then break end
            end
        end
        sel = nil
        if n == 0 then
            S:pop()
            msg = "No obvious safe pairs"
            refresh(false)
        else
            g.moves = g.moves + 1
            msg = ""
            afterMove()
        end
    end

    local function undo()
        if g.over then msg = "Game finished - press New" refresh(false) return end
        local snap = S:pop()
        if not okGame(snap) then S:clear() msg = "Nothing to undo" refresh(false) return end
        g, sel, msg = snap, nil, ""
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
        sel, msg = nil, ""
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
        for r = 7, 1, -1 do
            for i = r, 1, -1 do
                if g.pyr[idxOf(r, i)] ~= 0 then
                    local cx, cy = cardPos(r, i)
                    if inRect(x, y, cx, cy) then
                        if isFree(r, i) then
                            tapTarget({ kind = "p", idx = idxOf(r, i) })
                        else
                            msg = "That card is covered"
                            refresh(false)
                        end
                        return
                    end
                end
            end
        end
        if inRect(x, y, wasteX, rowY) and wasteTop() then
            tapTarget({ kind = "w" })
        elseif inRect(x, y, stockX, rowY) then
            drawStock()
        elseif hadMsg then
            refresh(false)
        end
    end

    local function paint(self, bb, bx, by)
        for r = 1, 7 do
            for i = 1, r do
                local id = g.pyr[idxOf(r, i)]
                if id ~= 0 then
                    local cx, cy = cardPos(r, i)
                    local free = isFree(r, i)
                    C.drawCard(bb, bx + cx, by + cy, CW, CH, id, {
                        band = vs - 4, big = free,
                        sel = sel and sel.kind == "p" and sel.idx == idxOf(r, i),
                    })
                end
            end
        end
        -- stock
        if #g.stock > 0 then
            C.drawBack(bb, bx + stockX, by + rowY, CW, CH)
            K.drawText(bb, tostring(#g.stock), 56, bx + stockX, by + rowY, CW, CH, true, true)
        else
            C.drawSlot(bb, bx + stockX, by + rowY, CW, CH, nil)
            if g.recycles > 0 and #g.waste > 0 then
                K.drawText(bb, "Redeal", 30, bx + stockX, by + rowY, CW, CH, false, true)
            end
        end
        -- waste
        local wt = wasteTop()
        if wt then
            C.drawCard(bb, bx + wasteX, by + rowY, CW, CH, wt, { big = true, sel = sel and sel.kind == "w" })
        else
            C.drawSlot(bb, bx + wasteX, by + rowY, CW, CH, nil)
        end
        -- hint text on the right of the bottom row
        local tx = wasteX + CW + math.floor(20 * u)
        K.drawText(bb, "Pairs of 13", 36, bx + tx, by + rowY + math.floor(10 * u), Bw - tx, math.floor(50 * u), false, true)
        K.drawText(bb, "K alone", 36, bx + tx, by + rowY + math.floor(62 * u), Bw - tx, math.floor(50 * u), false, false)
        K.drawText(bb, "A=1 J=11 Q=12", 30, bx + tx, by + rowY + math.floor(114 * u), Bw - tx, math.floor(50 * u), false, false)
    end

    local board = K.board(Bw, Bh, paint, onTap)
    local row = K.row({
        { text = "New", callback = newGame },
        { text = "Undo", callback = undo },
        { text = "Draw", callback = drawStock },
        { text = "Auto", callback = autoMove },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)

    root = K.root(L, { title = "Pyramid", status = status, board = board, rows = { row }, on_close = on_close })
    status.set(statusText())
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
