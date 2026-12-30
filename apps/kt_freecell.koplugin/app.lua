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
            background = Blitbuffer.ColorRGB32(255, 224, 224, 0xFF),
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
        background = Blitbuffer.ColorRGB32(208, 32, 32, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ENGINE START (card kit + FreeCell rules; the kit needs a Blitbuffer stub in tests)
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

-- ===== FreeCell =====
local MSSUIT = { [0] = 4, [1] = 3, [2] = 2, [3] = 1 } -- Microsoft order C D H S -> ours

-- Microsoft FreeCell deal: returns 8 columns (bottom -> top) for game number `num`
local function msDeal(num)
    local seed = num
    local function rand()
        seed = (seed * 214013 + 2531011) % 4294967296
        return math.floor(seed / 65536) % 32768
    end
    local cards = {}
    for i = 0, 51 do cards[i] = i end
    local left, deck = 52, {}
    for i = 0, 51 do
        local j = rand() % left
        deck[i] = cards[j]
        left = left - 1
        cards[j] = cards[left]
    end
    local cols = { {}, {}, {}, {}, {}, {}, {}, {} }
    for i = 0, 51 do
        local c = deck[i]
        local col = cols[i % 8 + 1]
        col[#col + 1] = C.mk(MSSUIT[c % 4], math.floor(c / 4) + 1)
    end
    return cols
end

local function sameRunStep(a, b) -- b may sit on a
    return C.rank(a) == C.rank(b) + 1 and C.isRed(a) ~= C.isRed(b)
end
local function validRun(col, i)
    for k = i, #col - 1 do
        if not sameRunStep(col[k], col[k + 1]) then return false end
    end
    return true
end
-- how many cards can move at once: (free cells + 1) * 2 ^ (empty columns not counting the target)
local function maxMove(free_cells, empty_cols)
    return (free_cells + 1) * 2 ^ empty_cols
end
-- a random deal from the classic 1-32000, skipping #11982, the one deal known to have no solution
-- (typing its number with "Game #" still opens it); rnd(lo, hi) is math.random by default
local UNSOLVABLE = 11982
local function randomDeal(rnd)
    local n = (rnd or math.random)(1, 31999)
    if n >= UNSOLVABLE then n = n + 1 end
    return n
end
-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local S = C.session("freecell")
    local L = C.layout(1)
    local Bw, Bh, u = L.boardW, L.boardH, L.u
    local status = K.status(L.W, L.status, 34)
    local root
    local sel, msg = nil, ""
    local g = S:load()

    local function newGameState(num)
        return { num = num, cols = msDeal(num), cells = { 0, 0, 0, 0 }, found = { 0, 0, 0, 0 },
            moves = 0, over = false }
    end
    if type(g) ~= "table" or type(g.cols) ~= "table" or #g.cols ~= 8 or not g.num then
        g = newGameState(randomDeal())
        S:clear()
    end

    -- geometry
    local colw = math.floor(Bw / 8)
    local gapx = math.floor(10 * u)
    local CW = colw - gapx
    local CH = math.floor(CW * 1.4)
    local mx = math.floor((Bw - 8 * colw) / 2)
    local topY = math.floor(6 * u)
    local ty = topY + CH + math.floor(28 * u)
    local function colX(c) return mx + (c - 1) * colw + math.floor(gapx / 2) end
    local function geoOff()
        local maxn = 2
        for c = 1, 8 do maxn = math.max(maxn, #g.cols[c]) end
        local off = math.floor((Bh - ty - CH - 8 * u) / (maxn - 1))
        return math.max(math.floor(36 * u), math.min(off, math.floor(CH * 0.40)))
    end

    -- rules (sameRunStep, validRun: in the ENGINE section above the app)
    local function freeCells()
        local n = 0
        for k = 1, 4 do if g.cells[k] == 0 then n = n + 1 end end
        return n
    end
    local function emptyCols(except)
        local n = 0
        for c = 1, 8 do if c ~= except and #g.cols[c] == 0 then n = n + 1 end end
        return n
    end
    local function selIds()
        if not sel then return {} end
        if sel.kind == "cell" then return { g.cells[sel.k] } end
        local col, r = g.cols[sel.c], {}
        for i = sel.i, #col do r[#r + 1] = col[i] end
        return r
    end
    local function removeSel()
        if sel.kind == "cell" then
            g.cells[sel.k] = 0
        else
            local col = g.cols[sel.c]
            for i = #col, sel.i, -1 do col[i] = nil end
        end
    end
    local function totalFound()
        return g.found[1] + g.found[2] + g.found[3] + g.found[4]
    end

    local function statusText()
        if msg ~= "" then return msg end
        local st = S:stat("all")
        if g.over then
            return string.format("You win! Game #%d in %d moves", g.num, g.moves)
        end
        return string.format("Game #%d   Moves %d   Won %d/%d", g.num, g.moves, st.won, st.played)
    end
    local function refresh(full)
        status.set(statusText())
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
        if #ids ~= 1 then return false end
        local s = C.suit(ids[1])
        if C.rank(ids[1]) ~= g.found[s] + 1 then return false end
        commit(function() removeSel(); g.found[s] = g.found[s] + 1 end)
        return true
    end
    local function tryCell(k)
        local ids = selIds()
        if #ids ~= 1 or g.cells[k] ~= 0 then return false end
        commit(function() removeSel(); g.cells[k] = ids[1] end)
        return true
    end
    local function tryCol(c)
        local ids = selIds()
        if #ids == 0 then return false end
        local dest = g.cols[c]
        if #dest > 0 and not sameRunStep(dest[#dest], ids[1]) then return false end
        local maxm = maxMove(freeCells(), emptyCols(#dest == 0 and c or nil))
        if sel.kind == "col" and sel.c ~= c and #dest == 0 then
            -- moving to an empty column: the destination does not count as helper (already excluded)
        end
        if #ids > maxm then
            msg = string.format("Only %d cards can move now", maxm)
            return nil
        end
        commit(function()
            removeSel()
            for _, id in ipairs(ids) do dest[#dest + 1] = id end
        end)
        return true
    end

    local function safeFound(id)
        local r, s = C.rank(id), C.suit(id)
        if r ~= g.found[s] + 1 then return false end
        if r <= 2 then return true end
        local a, b = 2, 3
        if C.isRed(id) then a, b = 1, 4 end
        return g.found[a] >= r - 1 and g.found[b] >= r - 1
    end
    local function autoMove()
        if g.over then return end
        S:push(g)
        local n = 0
        local moved = true
        while moved do
            moved = false
            for k = 1, 4 do
                local id = g.cells[k]
                if id ~= 0 and safeFound(id) then
                    g.cells[k] = 0
                    g.found[C.suit(id)] = g.found[C.suit(id)] + 1
                    n, moved = n + 1, true
                end
            end
            for c = 1, 8 do
                local col = g.cols[c]
                local id = col[#col]
                if id and safeFound(id) then
                    col[#col] = nil
                    g.found[C.suit(id)] = g.found[C.suit(id)] + 1
                    n, moved = n + 1, true
                end
            end
        end
        sel = nil
        if n == 0 then
            S:pop()
            msg = "No safe cards to move up"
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

    local function startGame(num)
        if g.moves > 0 and not g.over then
            S:stat("all").played = S:stat("all").played + 1
        end
        g = newGameState(num)
        S:clear()
        sel, msg = nil, ""
        S:save(g)
        refresh(true)
    end

    local function askNumber()
        local InputDialog = require("ui/widget/inputdialog")
        local dlg
        dlg = InputDialog:new{
            title = "Game number (1 - 1000000)",
            input = "", input_type = "number",
            buttons = {{
                { text = "Cancel", callback = function() UIManager:close(dlg) root:refresh(false) end },
                { text = "Play", is_enter_default = true, callback = function()
                    local n = tonumber(dlg:getInputText())
                    UIManager:close(dlg)
                    if n and n >= 1 and n <= 1000000 then startGame(math.floor(n)) else root:refresh(false) end
                end },
            }},
        }
        UIManager:show(dlg)
        pcall(function() dlg:onShowKeyboard() end)
    end

    -- input
    local function select_(s)
        sel = s
        refresh(false)
    end
    local function tapTop(x)
        local k = math.floor((x - mx) / colw) + 1
        if k < 1 or k > 8 then return end
        if k <= 4 then
            if sel and sel.kind == "cell" and sel.k == k then
                if not tryFound() then select_(nil) end
            elseif sel and g.cells[k] == 0 then
                if not tryCell(k) then msg = "Only one card fits a cell" select_(sel) end
            elseif g.cells[k] ~= 0 then
                select_({ kind = "cell", k = k })
            end
        else
            if sel then
                if not tryFound() then msg = "Card cannot go up yet" select_(sel) end
            end
        end
    end
    local function tapCol(c, y)
        local col = g.cols[c]
        local n = #col
        local idx = C.stackHit(n, ty, geoOff(), CH, y)
        if idx == nil and n > 0 and y >= ty then idx = n end
        if sel then
            if sel.kind == "col" and sel.c == c and idx == sel.i then
                if idx == n and tryFound() then return end
                select_(nil)
                return
            end
            local r = tryCol(c)
            if r then return end
            if r == nil then select_(sel) return end -- supermove limit message
            if idx and validRun(col, idx) then
                select_({ kind = "col", c = c, i = idx })
            else
                msg = "Illegal move"
                select_(sel)
            end
        elseif idx then
            if validRun(col, idx) then
                select_({ kind = "col", c = c, i = idx })
            else
                msg = "Not an ordered run"
                refresh(false)
            end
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
            if c >= 1 and c <= 8 then tapCol(c, y - 0) end
        end
    end

    local function paint(self, bb, bx, by)
        local off = geoOff()
        for k = 1, 4 do
            local x = bx + colX(k)
            local id = g.cells[k]
            if id ~= 0 then
                C.drawCard(bb, x, by + topY, CW, CH, id, { big = true, sel = sel and sel.kind == "cell" and sel.k == k })
            else
                C.drawSlot(bb, x, by + topY, CW, CH, nil)
            end
        end
        for s = 1, 4 do
            local x = bx + colX(4 + s)
            if g.found[s] > 0 then
                C.drawCard(bb, x, by + topY, CW, CH, C.mk(s, g.found[s]), { big = true })
            else
                C.drawSlot(bb, x, by + topY, CW, CH, C.SUITS[s])
            end
        end
        for c = 1, 8 do
            local col = g.cols[c]
            local x = bx + colX(c)
            if #col == 0 then
                C.drawSlot(bb, x, by + ty, CW, CH, nil)
            end
            for i, id in ipairs(col) do
                local y = by + ty + (i - 1) * off
                local last = i == #col
                C.drawCard(bb, x, y, CW, CH, id, {
                    band = last and math.floor(CH * 0.40) or off, big = last,
                    sel = sel and sel.kind == "col" and sel.c == c and i >= sel.i,
                })
            end
        end
    end

    local board = K.board(Bw, Bh, paint, onTap)
    local row = K.row({
        { text = "New", callback = function() startGame(randomDeal()) end },
        { text = "Undo", callback = undo },
        { text = "Auto", callback = autoMove },
        { text = "Game #", callback = askNumber },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 32)

    root = K.root(L, { title = "FreeCell", status = status, board = board, rows = { row }, on_close = on_close })
    status.set(statusText())
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
