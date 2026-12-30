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
            background = Blitbuffer.ColorRGB32(221, 227, 245, 0xFF),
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
        background = Blitbuffer.ColorRGB32(16, 48, 128, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ENGINE START (card kit + Klondike rules; the kit needs a Blitbuffer stub in tests)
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
        self.stats = self.st:readSetting("stats") or {}
        local ok, g = pcall(function() return self.st:readSetting("game") end)
        self.hist = self.st:readSetting("hist") or {}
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
        if not s then s = { played = 0, won = 0 }; self.stats[key] = s end
        return s
    end
    return S
end

-- row of buttons with long-press support helper
-- ===== end card kit =====

-- ===== Klondike =====
local function newGameState(draw3)
    local deck = {}
    for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = C.mk(s, r) end end
    C.shuffle(deck)
    local st = { cols = {}, dn = {}, stock = {}, waste = {}, found = { 0, 0, 0, 0 },
        moves = 0, over = false, draw3 = draw3 and true or false }
    local p = 1
    for c = 1, 7 do
        st.cols[c] = {}
        for _ = 1, c do st.cols[c][#st.cols[c] + 1] = deck[p]; p = p + 1 end
        st.dn[c] = c - 1
    end
    while p <= 52 do st.stock[#st.stock + 1] = deck[p]; p = p + 1 end
    return st
end
local function validState(t)
    if type(t) ~= "table" or type(t.cols) ~= "table" or #t.cols ~= 7 then return false end
    if type(t.dn) ~= "table" or type(t.stock) ~= "table" or type(t.waste) ~= "table" then return false end
    if type(t.found) ~= "table" or #t.found ~= 4 then return false end
    local n = #t.stock + #t.waste + t.found[1] + t.found[2] + t.found[3] + t.found[4]
    for c = 1, 7 do
        if type(t.cols[c]) ~= "table" or type(t.dn[c]) ~= "number" then return false end
        n = n + #t.cols[c]
    end
    return n == 52
end
-- a card (or the bottom card of a run) may go on a column
local function canPlace(id, dest)
    if #dest == 0 then return C.rank(id) == 13 end
    local top = dest[#dest]
    return C.rank(top) == C.rank(id) + 1 and C.isRed(top) ~= C.isRed(id)
end
-- turn n cards from the stock onto the waste (the last one turned is on top);
-- with the stock empty, turn the waste back over to make a new stock
local function turnStock(g, n)
    if #g.stock > 0 then
        for _ = 1, n do
            if #g.stock == 0 then break end
            g.waste[#g.waste + 1] = g.stock[#g.stock]
            g.stock[#g.stock] = nil
        end
    else
        for i = #g.waste, 1, -1 do
            g.stock[#g.stock + 1] = g.waste[i]
            g.waste[i] = nil
        end
    end
end
-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local S = C.session("klondike", 100)
    local L = C.layout(1)
    local Bw, Bh, u = L.boardW, L.boardH, L.u
    local status = K.status(L.W, L.status, 34)
    local root
    local sel, msg = nil, ""
    local g = S:load()

    if not validState(g) then
        g = newGameState(false)
        S:clear()
    end

    -- geometry
    local colw = math.floor(Bw / 7)
    local gapx = math.floor(12 * u)
    local CW = colw - gapx
    local CH = math.floor(CW * 1.38)
    local mx = math.floor((Bw - 7 * colw) / 2)
    local topY = math.floor(6 * u)
    local ty = topY + CH + math.floor(22 * u)
    local function colX(c) return mx + (c - 1) * colw + math.floor(gapx / 2) end
    local OFF_DN = math.floor(22 * u)
    local OFF_UP = math.floor(CH * 0.30)
    local MIN_UP = math.floor(36 * u)

    -- y offsets (relative to ty) of every card in column c; returns ys, upOff
    local function colGeom(c)
        local col, dn = g.cols[c], g.dn[c]
        local n = #col
        local ys = {}
        if n == 0 then return ys, OFF_UP end
        local up = n - dn
        local avail = Bh - ty - CH - math.floor(6 * u)
        local off = OFF_UP
        if up > 1 then
            off = math.floor((avail - dn * OFF_DN) / (up - 1))
            off = math.max(MIN_UP, math.min(OFF_UP, off))
        end
        local y = 0
        for i = 1, n do
            ys[i] = y
            y = y + (i <= dn and OFF_DN or off)
        end
        return ys, off
    end

    -- rules
    local function totalFound()
        return g.found[1] + g.found[2] + g.found[3] + g.found[4]
    end
    local function selIds()
        if not sel then return {} end
        if sel.kind == "waste" then return { g.waste[#g.waste] } end
        if sel.kind == "found" then return { C.mk(sel.s, g.found[sel.s]) } end
        local col, r = g.cols[sel.c], {}
        for i = sel.i, #col do r[#r + 1] = col[i] end
        return r
    end
    local function flip(c)
        local col = g.cols[c]
        if #col > 0 and g.dn[c] >= #col then g.dn[c] = #col - 1 end
    end
    local function removeSel()
        if sel.kind == "waste" then
            g.waste[#g.waste] = nil
        elseif sel.kind == "found" then
            g.found[sel.s] = g.found[sel.s] - 1
        else
            local col = g.cols[sel.c]
            for i = #col, sel.i, -1 do col[i] = nil end
            flip(sel.c)
        end
    end

    local function statusText()
        if msg ~= "" then return msg end
        local st = S:stat("all")
        if g.over then
            return string.format("You win! %d moves", g.moves)
        end
        return string.format("Draw %d  Moves %d  Stock %d  Won %d/%d",
            g.draw3 and 3 or 1, g.moves, #g.stock, st.won, st.played)
    end
    local btn_draw
    local function refresh(full)
        status.set(statusText())
        if btn_draw then K.setBtn(btn_draw, g.draw3 and "Draw 3" or "Draw 1", false) end
        root:refresh(full)
    end

    local function afterMove()
        sel = nil
        if totalFound() == 52 and not g.over then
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

    local function tryFound()
        local ids = selIds()
        if #ids ~= 1 or sel.kind == "found" then return false end
        local s = C.suit(ids[1])
        if C.rank(ids[1]) ~= g.found[s] + 1 then return false end
        commit(function() removeSel(); g.found[s] = g.found[s] + 1 end)
        return true
    end
    local function tryCol(c)
        local ids = selIds()
        if #ids == 0 then return false end
        if sel.kind == "col" and sel.c == c then return false end
        local dest = g.cols[c]
        if not canPlace(ids[1], dest) then return false end
        commit(function()
            removeSel()
            for _, id in ipairs(ids) do dest[#dest + 1] = id end
        end)
        return true
    end

    local function drawStock()
        local n = g.draw3 and 3 or 1
        if #g.stock == 0 and #g.waste == 0 then return end
        S:push(g)
        turnStock(g, n)
        g.moves = g.moves + 1
        afterMove()
    end

    local function autoMove()
        if g.over then return end
        S:push(g)
        local n = 0
        local moved = true
        while moved do
            moved = false
            local id = g.waste[#g.waste]
            if id and C.rank(id) == g.found[C.suit(id)] + 1 then
                g.waste[#g.waste] = nil
                g.found[C.suit(id)] = g.found[C.suit(id)] + 1
                n, moved = n + 1, true
            end
            for c = 1, 7 do
                local col = g.cols[c]
                local cid = col[#col]
                if cid and C.rank(cid) == g.found[C.suit(cid)] + 1 then
                    col[#col] = nil
                    flip(c)
                    g.found[C.suit(cid)] = g.found[C.suit(cid)] + 1
                    n, moved = n + 1, true
                end
            end
        end
        sel = nil
        if n == 0 then
            S:pop()
            msg = "Nothing can go up yet"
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
        if not snap then msg = "Nothing to undo" refresh(false) return end
        g, sel, msg = snap, nil, ""
        S:save(g)
        refresh(false)
    end

    local function startGame()
        if g.moves > 0 and not g.over then
            S:stat("all").played = S:stat("all").played + 1
        end
        g = newGameState(g.draw3)
        S:clear()
        sel, msg = nil, ""
        S:save(g)
        refresh(true)
    end
    local function toggleDraw()
        g.draw3 = not g.draw3
        msg = g.draw3 and "Drawing 3 cards at a time" or "Drawing 1 card at a time"
        S:save(g)
        refresh(false)
    end

    -- input
    local function select_(s)
        sel = s
        refresh(false)
    end
    local function hitCol(c, y)
        local col = g.cols[c]
        local n = #col
        if n == 0 then return nil end
        local ys, off = colGeom(c)
        local ry = y - ty
        if ry >= ys[n] and ry < ys[n] + CH then return n end
        for i = n - 1, 1, -1 do
            if ry >= ys[i] and ry < ys[i + 1] then
                if i > g.dn[c] then return i end
                return nil
            end
        end
        return nil
    end
    local function tapTop(x)
        local k = math.floor((x - mx) / colw) + 1
        if k < 1 or k > 7 then return end
        if k == 1 then
            sel = nil
            drawStock()
        elseif k == 2 or (k == 3 and g.draw3) then
            if #g.waste == 0 then return end
            if sel and sel.kind == "waste" then
                if not tryFound() then select_(nil) end
            else
                select_({ kind = "waste" })
            end
        elseif k >= 4 then
            local s = k - 3
            if sel then
                if sel.kind == "found" then select_(nil) return end
                if not tryFound() then msg = "Card cannot go up yet" select_(sel) end
            elseif g.found[s] > 0 then
                select_({ kind = "found", s = s })
            end
        end
    end
    local function tapCol(c, y)
        local col = g.cols[c]
        local n = #col
        local idx = hitCol(c, y)
        if sel then
            if sel.kind == "col" and sel.c == c and idx == sel.i then
                if idx == n and tryFound() then return end
                select_(nil)
                return
            end
            if tryCol(c) then return end
            if idx then
                select_({ kind = "col", c = c, i = idx })
            else
                msg = "Illegal move"
                select_(sel)
            end
        elseif idx then
            select_({ kind = "col", c = c, i = idx })
        end
    end
    local function onTap(_, x, y)
        local hadMsg = msg ~= ""
        msg = ""
        if g.over then if hadMsg then refresh(false) end return end
        if y < ty - math.floor(8 * u) then
            tapTop(x)
        else
            local c = math.floor((x - mx) / colw) + 1
            if c >= 1 and c <= 7 then tapCol(c, y) end
        end
    end

    local function paint(self, bb, bx, by)
        -- stock
        if #g.stock > 0 then
            C.drawBack(bb, bx + colX(1), by + topY, CW, CH)
        else
            C.drawSlot(bb, bx + colX(1), by + topY, CW, CH, nil)
            if #g.waste > 0 then
                local cx, cy = bx + colX(1) + math.floor(CW / 2), by + topY + math.floor(CH / 2)
                local r = math.floor(CW * 0.22)
                bb:paintCircle(cx, cy, r, GRAY_9)
                bb:paintCircle(cx, cy, r - math.floor(7 * u), WHITE)
            end
        end
        -- waste (fan of up to 3 in draw-3 mode)
        if #g.waste == 0 then
            C.drawSlot(bb, bx + colX(2), by + topY, CW, CH, nil)
        else
            local show = g.draw3 and math.min(3, #g.waste) or 1
            local fan = math.floor(40 * u)
            for k = 1, show do
                local id = g.waste[#g.waste - show + k]
                local top = k == show
                C.drawCard(bb, bx + colX(2) + (k - 1) * fan, by + topY, CW, CH, id,
                    { big = top, band = top and nil or fan, sel = top and sel and sel.kind == "waste" })
            end
        end
        for s = 1, 4 do
            local x = bx + colX(3 + s)
            if g.found[s] > 0 then
                C.drawCard(bb, x, by + topY, CW, CH, C.mk(s, g.found[s]),
                    { big = true, sel = sel and sel.kind == "found" and sel.s == s })
            else
                C.drawSlot(bb, x, by + topY, CW, CH, C.SUITS[s])
            end
        end
        for c = 1, 7 do
            local col = g.cols[c]
            local x = bx + colX(c)
            if #col == 0 then
                C.drawSlot(bb, x, by + ty, CW, CH, "K")
            end
            local ys, off = colGeom(c)
            for i, id in ipairs(col) do
                local y = by + ty + ys[i]
                if i <= g.dn[c] then
                    C.drawBackStrip(bb, x, y, CW, OFF_DN + 2)
                else
                    local last = i == #col
                    C.drawCard(bb, x, y, CW, CH, id, {
                        band = last and math.floor(CH * 0.40) or off, big = last,
                        sel = sel and sel.kind == "col" and sel.c == c and i >= sel.i,
                    })
                end
            end
        end
    end

    local board = K.board(Bw, Bh, paint, onTap)
    local row = K.row({
        { text = "New", callback = startGame },
        { text = "Undo", callback = undo },
        { text = "Auto", callback = autoMove },
        { text = g.draw3 and "Draw 3" or "Draw 1", callback = toggleDraw },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)
    btn_draw = row.buttons[4]

    root = K.root(L, { title = "Klondike", status = status, board = board, rows = { row }, on_close = on_close })
    status.set(statusText())
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
