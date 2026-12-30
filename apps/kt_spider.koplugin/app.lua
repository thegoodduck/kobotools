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

-- ENGINE START (card kit + Spider rules; the kit needs a Blitbuffer stub in tests)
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

-- ===== Spider =====
local function newGameState(nsuits)
    local deck = {}
    local order = { 1, 2, 3, 4 }
    local used = nsuits == 1 and { 1 } or (nsuits == 2 and { 1, 2 } or { 1, 2, 3, 4 })
    local copies = 8 / #used
    for _, s in ipairs(used) do
        for _ = 1, copies do
            for r = 1, 13 do deck[#deck + 1] = C.mk(s, r) end
        end
    end
    C.shuffle(deck)
    local st = { suits = nsuits, cols = {}, down = {}, stock = {}, done = 0, moves = 0, over = false }
    for c = 1, 10 do
        local n = c <= 4 and 6 or 5
        st.cols[c] = {}
        for _ = 1, n do st.cols[c][#st.cols[c] + 1] = table.remove(deck) end
        st.down[c] = n - 1
    end
    st.stock = deck
    return st
end

-- a run may start at face-up card i and must be one suit, descending
local function spiderValidRun(g, c, i)
    local col = g.cols[c]
    if i <= g.down[c] or i > #col then return false end
    for k = i, #col - 1 do
        if C.suit(col[k]) ~= C.suit(col[k + 1]) or C.rank(col[k]) ~= C.rank(col[k + 1]) + 1 then
            return false
        end
    end
    return true
end
-- turn the top card face up when no face-up card is left
local function spiderReveal(g, c)
    local n = #g.cols[c]
    if g.down[c] >= n then g.down[c] = math.max(0, n - 1) end
end
-- remove a finished King-to-Ace run of one suit from the top of column c
local function spiderComplete(g, c)
    local col = g.cols[c]
    local n = #col
    if n < 13 then return end
    if n - 12 <= g.down[c] then return end -- every card of the run must be face up
    local s = C.suit(col[n])
    for k = 0, 12 do
        local id = col[n - k]
        if C.suit(id) ~= s or C.rank(id) ~= k + 1 then return end
    end
    for _ = 1, 13 do col[#col] = nil end
    g.done = g.done + 1
    spiderReveal(g, c)
end
local function spiderCanDrop(g, id, c)
    local col = g.cols[c]
    return #col == 0 or C.rank(col[#col]) == C.rank(id) + 1
end
-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local S = C.session("spider")
    local L = C.layout(1)
    local Bw, Bh, u = L.boardW, L.boardH, L.u
    local status = K.status(L.W, L.status, 34)
    local root
    local sel, msg = nil, ""
    local g = S:load()

    if type(g) ~= "table" or type(g.cols) ~= "table" or #g.cols ~= 10 or not g.suits then
        g = newGameState(1)
        S:clear()
    end

    -- geometry
    local colw = math.floor(Bw / 10)
    local gapx = math.floor(8 * u)
    local CW = colw - gapx
    local CH = math.floor(CW * 1.42)
    local mx = math.floor((Bw - 10 * colw) / 2)
    local ty = math.floor(8 * u)
    local function colX(c) return mx + (c - 1) * colw + math.floor(gapx / 2) end
    -- per column spacing: returns dOff (face-down), uOff (face-up)
    local function offsets(c)
        local col = g.cols[c]
        local n = #col
        local d = math.min(g.down[c], n)
        local dOff, uOff = math.floor(26 * u), math.floor(CH * 0.44)
        local avail = Bh - ty - CH - math.floor(6 * u)
        local need = d * dOff + math.max(0, n - d - 1) * uOff
        if need > avail then
            local f = avail / need
            dOff = math.max(math.floor(10 * u), math.floor(dOff * f))
            uOff = math.max(math.floor(30 * u), math.floor(uOff * f))
        end
        return dOff, uOff
    end
    local function yOf(c, i)
        local dOff, uOff = offsets(c)
        local d = g.down[c]
        if i - 1 <= d then return ty + (i - 1) * dOff end
        return ty + d * dOff + (i - 1 - d) * uOff
    end
    local function hit(c, y)
        local n = #g.cols[c]
        for i = n, 1, -1 do
            local yi = yOf(c, i)
            if y >= yi then
                if i == n and y >= yi + CH then return nil end
                return i
            end
        end
        return nil
    end

    -- rules (pure functions above the app, in the ENGINE section)
    local function validRun(c, i) return spiderValidRun(g, c, i) end
    local function reveal(c) return spiderReveal(g, c) end
    local function checkComplete(c) return spiderComplete(g, c) end
    local function canDrop(id, c) return spiderCanDrop(g, id, c) end

    local function statusText()
        if msg ~= "" then return msg end
        if g.over then return string.format("You win! %d moves", g.moves) end
        local st = S:stat("s" .. g.suits)
        return string.format("%d suit%s  Stock %d  Done %d/8  Won %d/%d", g.suits, g.suits > 1 and "s" or "",
            #g.stock / 10, g.done, st.won, st.played)
    end
    local function refresh(full)
        status.set(statusText())
        root:refresh(full)
    end
    local function afterMove()
        sel = nil
        if g.done == 8 and not g.over then
            g.over = true
            local st = S:stat("s" .. g.suits)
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

    local function moveSel(c)
        local col = g.cols[sel.c]
        local ids = {}
        for i = sel.i, #col do ids[#ids + 1] = col[i] end
        local src = sel.c
        commit(function()
            for i = #col, sel.i, -1 do col[i] = nil end
            reveal(src)
            local dest = g.cols[c]
            for _, id in ipairs(ids) do dest[#dest + 1] = id end
            checkComplete(c)
        end)
    end

    local function dealRow()
        if g.over then return end
        if #g.stock == 0 then msg = "Stock is empty" refresh(false) return end
        for c = 1, 10 do
            if #g.cols[c] == 0 then msg = "Fill every empty column first" sel = nil refresh(false) return end
        end
        commit(function()
            for c = 1, 10 do
                g.cols[c][#g.cols[c] + 1] = table.remove(g.stock)
            end
            for c = 1, 10 do checkComplete(c) end
        end)
    end

    local function undo()
        if g.over then msg = "Game finished - press New" refresh(false) return end
        local snap = S:pop()
        if not snap then msg = "Nothing to undo" refresh(false) return end
        g, sel, msg = snap, nil, ""
        S:save(g)
        refresh(false)
    end

    local function startGame(nsuits)
        if g.moves > 0 and not g.over then
            local st = S:stat("s" .. g.suits)
            st.played = st.played + 1
        end
        g = newGameState(nsuits)
        S:clear()
        sel, msg = nil, ""
        S:save(g)
        refresh(true)
    end
    local function askNew()
        local ButtonDialog = require("ui/widget/buttondialog")
        local dlg
        local function pick(n) return function() UIManager:close(dlg) startGame(n) end end
        dlg = ButtonDialog:new{
            title = "New Spider game",
            title_align = "center",
            buttons = {
                {{ text = "1 suit  (easy)", callback = pick(1) }},
                {{ text = "2 suits  (medium)", callback = pick(2) }},
                {{ text = "4 suits  (hard)", callback = pick(4) }},
                {{ text = "Cancel", callback = function() UIManager:close(dlg) root:refresh(false) end }},
            },
        }
        UIManager:show(dlg)
    end

    -- best destination for the selected run (used when tapping the selected run again)
    local function autoDest()
        local first = g.cols[sel.c][sel.i]
        local best, bscore
        for c = 1, 10 do
            if c ~= sel.c and canDrop(first, c) then
                local col = g.cols[c]
                local score
                if #col == 0 then
                    score = (sel.i > 1) and 1 or -1 -- pointless to move a whole column to an empty one
                else
                    score = (C.suit(col[#col]) == C.suit(first)) and 100 or 50
                    score = score + #col
                end
                if not bscore or score > bscore then best, bscore = c, score end
            end
        end
        if bscore and bscore > 0 then return best end
        return nil
    end

    local function tapCol(c, y)
        local idx = hit(c, y)
        if sel then
            if sel.c == c then
                if idx == sel.i then
                    local d = autoDest()
                    if d then moveSel(d) else sel = nil refresh(false) end
                elseif idx and validRun(c, idx) then
                    sel = { c = c, i = idx }
                    refresh(false)
                else
                    sel = nil
                    refresh(false)
                end
                return
            end
            local first = g.cols[sel.c][sel.i]
            if canDrop(first, c) then
                moveSel(c)
            elseif idx and validRun(c, idx) then
                sel = { c = c, i = idx }
                refresh(false)
            else
                msg = "Illegal move"
                refresh(false)
            end
        elseif idx then
            if validRun(c, idx) then
                sel = { c = c, i = idx }
                refresh(false)
            elseif idx > g.down[c] then
                msg = "Run must be one suit, in order"
                refresh(false)
            end
        end
    end
    local function onTap(_, x, y)
        local hadMsg = msg ~= ""
        msg = ""
        if g.over then if hadMsg then refresh(false) end return end
        local c = math.floor((x - mx) / colw) + 1
        if c >= 1 and c <= 10 then
            tapCol(c, y)
        elseif hadMsg then
            refresh(false)
        end
    end

    local function paint(self, bb, bx, by)
        for c = 1, 10 do
            local col = g.cols[c]
            local x = bx + colX(c)
            if #col == 0 then
                C.drawSlot(bb, x, by + ty, CW, CH, nil)
            end
            local dOff, uOff = offsets(c)
            for i, id in ipairs(col) do
                local y = by + yOf(c, i)
                if i <= g.down[c] then
                    C.drawBackStrip(bb, x, y, CW, dOff + math.floor(4 * u))
                else
                    local last = i == #col
                    C.drawCard(bb, x, y, CW, CH, id, {
                        band = last and math.floor(CH * 0.38) or uOff, big = last,
                        sel = sel and sel.c == c and i >= sel.i,
                    })
                end
            end
        end
    end

    local board = K.board(Bw, Bh, paint, onTap)
    local row = K.row({
        { text = "New", callback = askNew },
        { text = "Undo", callback = undo },
        { text = "Deal", callback = dealRow },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)

    root = K.root(L, { title = "Spider", status = status, board = board, rows = { row }, on_close = on_close })
    status.set(statusText())
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
