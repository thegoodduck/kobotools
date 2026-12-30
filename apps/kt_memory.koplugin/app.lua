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

-- ===== Memory (card matching) =====
local NSYM = 12
-- sizes double as difficulty levels: 4, 6, 8 and 12 pairs
local SIZES = { ["2x4"] = { cols = 2, rows = 4 }, ["3x4"] = { cols = 3, rows = 4 }, ["4x4"] = { cols = 4, rows = 4 }, ["4x6"] = { cols = 4, rows = 6 } }
local SIZE_ORDER = { "2x4", "3x4", "4x4", "4x6" }

-- symbol k (1..12) drawn centred on (cx, cy) with half-size s
local function draw_sym(bb, k, cx, cy, s, fg, bg)
    -- colour-aware drawing via ktkit when available (KOReader's paint* would grey colours)
    local KK = package.loaded["ktkit"]
    local function R(_, x, y, w, h, c) if KK then KK.fill(bb, x, y, w, h, c) else bb:paintRect(x, y, w, h, c) end end
    local function C(_, x, y, r, c, t) if KK then KK.circle(bb, x, y, r, c, t) else bb:paintCircle(x, y, r, c, t or r) end end
    local function Ln(_, x1, y1, x2, y2, t, c) if KK then KK.line(bb, x1, y1, x2, y2, t, c) else K.line(bb, x1, y1, x2, y2, t, c) end end
    local t = math.max(3, math.floor(s / 4))
    if k == 1 then -- disc
        C(bb, cx, cy, s, fg)
    elseif k == 2 then -- square
        R(bb, cx - s, cy - s, 2 * s, 2 * s, fg)
    elseif k == 3 then -- triangle
        for i = 0, 2 * s do
            local hw = math.floor(i / 2)
            R(bb, cx - hw, cy - s + i, 2 * hw + 1, 1, fg)
        end
    elseif k == 4 then -- diamond
        for i = 0, 2 * s do
            local hw = s - math.abs(i - s)
            R(bb, cx - hw, cy - s + i, 2 * hw + 1, 1, fg)
        end
    elseif k == 5 then -- ring
        C(bb, cx, cy, s, fg, t + 2)
    elseif k == 6 then -- plus
        R(bb, cx - s, cy - t, 2 * s, 2 * t, fg)
        R(bb, cx - t, cy - s, 2 * t, 2 * s, fg)
    elseif k == 7 then -- cross
        Ln(bb, cx - s, cy - s, cx + s, cy + s, t + 2, fg)
        Ln(bb, cx + s, cy - s, cx - s, cy + s, t + 2, fg)
    elseif k == 8 then -- star (pentagram)
        local pts = {}
        for i = 0, 4 do
            local a = -math.pi / 2 + i * 2 * math.pi / 5
            pts[i] = { math.floor(cx + s * math.cos(a)), math.floor(cy + s * math.sin(a)) }
        end
        for i = 0, 4 do
            local p, q = pts[i], pts[(i + 2) % 5]
            Ln(bb, p[1], p[2], q[1], q[2], t, fg)
        end
    elseif k == 9 then -- house
        for i = 0, s do
            R(bb, cx - i, cy - s + i, 2 * i + 1, 1, fg)
        end
        R(bb, cx - math.floor(s * 0.7), cy, math.floor(s * 1.4), s, fg)
        R(bb, cx - math.floor(s * 0.2), cy + math.floor(s * 0.3), math.floor(s * 0.4), math.floor(s * 0.7), bg)
    elseif k == 10 then -- crescent moon
        C(bb, cx, cy, s, fg)
        C(bb, cx + math.floor(s * 0.5), cy - math.floor(s * 0.25), math.floor(s * 0.85), bg)
    else -- letters
        local letter = (k == 11) and "A" or "K"
        K.drawText(bb, letter, s * 2.5, cx - s, cy - s, 2 * s, 2 * s, fg == WHITE, true)
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("memory")
    local size = "4x4"
    local bests, cards = {}, nil
    local moves, pairs_found, first, pending = 0, 0, nil, nil
    local L = K.layout(1)
    local B = L.board
    local status = K.status(L.W, L.status, 38)
    local root, sizeBtn

    local function dims()
        return SIZES[size].cols, SIZES[size].rows
    end

    local function shuffle(t)
        for i = #t, 2, -1 do
            local j = math.random(i)
            t[i], t[j] = t[j], t[i]
        end
    end

    local function newGame()
        local cols, rows = dims()
        local npairs = cols * rows / 2
        local pool = {}
        for k = 1, NSYM do pool[k] = k end
        shuffle(pool)
        local syms = {}
        for i = 1, npairs do
            syms[#syms + 1] = pool[i]
            syms[#syms + 1] = pool[i]
        end
        shuffle(syms)
        cards = {}
        for i, s in ipairs(syms) do
            cards[i] = { sym = s, face = false, matched = false }
        end
        moves, pairs_found, first, pending = 0, 0, nil, nil
    end

    local function save()
        if not st then return end
        pcall(function()
            local grid = {}
            for i, c in ipairs(cards) do grid[i] = { c.sym, c.matched and 1 or 0 } end
            st:saveSetting("size", size)
            st:saveSetting("bests", bests)
            st:saveSetting("grid", grid)
            st:saveSetting("moves", moves)
            st:saveSetting("pairs", pairs_found)
            st:flush()
        end)
    end

    local function bestText()
        return bests[size] and tostring(bests[size]) or "-"
    end

    local function updateStatus()
        local total = #cards / 2
        local t
        if pairs_found == total then
            t = string.format("Cleared in %d moves!  Best %s", moves, bestText())
        elseif pending then
            t = string.format("Moves %d   Tap to hide the pair", moves)
        else
            t = string.format("Moves %d   Pairs %d/%d   Best %s", moves, pairs_found, total, bestText())
        end
        status.set(t)
    end

    -- restore a saved game if it matches the current grid shape
    if st then
        local s = st:readSetting("size")
        if s and SIZES[s] then size = s end
        bests = st:readSetting("bests") or {}
        local grid = st:readSetting("grid")
        local cols, rows = dims()
        local okgrid = type(grid) == "table" and #grid == cols * rows
        if okgrid then for _, g in ipairs(grid) do if type(g) ~= "table" or type(g[1]) ~= "number" then okgrid = false end end end
        if okgrid then
            cards = {}
            pairs_found = 0
            for i, g in ipairs(grid) do
                cards[i] = { sym = g[1], face = false, matched = g[2] == 1 }
                if cards[i].matched then pairs_found = pairs_found + 1 end
            end
            pairs_found = pairs_found / 2
            moves = st:readSetting("moves") or 0
        end
    end
    if not cards then newGame() end

    local function paint(self, bb, x, y)
        local cols, rows = dims()
        local cw, ch = math.floor(B / cols), math.floor(B / rows)
        local ox, oy = math.floor((B - cw * cols) / 2), math.floor((B - ch * rows) / 2)
        local inset = math.floor(10 * L.u)
        local radius = math.floor(14 * L.u)
        for i, c in ipairs(cards) do
            local r, col = math.floor((i - 1) / cols), (i - 1) % cols
            local x0 = x + ox + col * cw + inset
            local y0 = y + oy + r * ch + inset
            local w, h = cw - 2 * inset, ch - 2 * inset
            local cx, cy = x0 + math.floor(w / 2), y0 + math.floor(h / 2)
            local sz = math.floor(math.min(w, h) * 0.30)
            if c.matched then
                bb:paintRoundedRect(x0, y0, w, h, Blitbuffer.COLOR_GRAY_D, radius)
                local KK = package.loaded["ktkit"]
                draw_sym(bb, c.sym, cx, cy, sz, KK and KK.SEQ[(c.sym - 1) % #KK.SEQ + 1] or BLACK, Blitbuffer.COLOR_GRAY_D)
            elseif c.face then
                bb:paintRoundedRect(x0, y0, w, h, WHITE, radius)
                local bw = (pending and (i == pending[1] or i == pending[2])) and 8 or 4
                bb:paintBorder(x0, y0, w, h, bw, BLACK, radius)
                local KK = package.loaded["ktkit"]
                draw_sym(bb, c.sym, cx, cy, sz, KK and KK.SEQ[(c.sym - 1) % #KK.SEQ + 1] or BLACK, WHITE)
            else
                local KK = package.loaded["ktkit"]
                if KK then KK.rrect(bb, x0, y0, w, h, KK.C.purple, radius) else bb:paintRoundedRect(x0, y0, w, h, Blitbuffer.COLOR_GRAY_5, radius) end
                bb:paintBorder(x0, y0, w, h, 4, BLACK, radius)
                K.drawText(bb, "?", 60, x0, y0, w, h, true, true)
            end
        end
    end

    local function onTap(_, bx, by)
        local cols, rows = dims()
        local cw, ch = math.floor(B / cols), math.floor(B / rows)
        local ox, oy = math.floor((B - cw * cols) / 2), math.floor((B - ch * rows) / 2)
        local col, r = math.floor((bx - ox) / cw), math.floor((by - oy) / ch)
        if bx < ox or by < oy or col < 0 or col >= cols or r < 0 or r >= rows then return end
        local idx = r * cols + col + 1
        if pairs_found == #cards / 2 then return end
        local hide = pending ~= nil
        if hide then
            cards[pending[1]].face = false
            cards[pending[2]].face = false
            pending = nil
        end
        local c = cards[idx]
        if c.matched or c.face then
            updateStatus()
            save()
            root:refresh(false)
            return
        end
        c.face = true
        if not first then
            first = idx
        else
            moves = moves + 1
            local f = cards[first]
            if f.sym == c.sym then
                f.matched, c.matched = true, true
                pairs_found = pairs_found + 1
                first = nil
                if pairs_found == #cards / 2 then
                    if not bests[size] or moves < bests[size] then bests[size] = moves end
                    updateStatus()
                    save()
                    root:refresh(true)
                    return
                end
            else
                pending = { first, idx }
                first = nil
            end
        end
        updateStatus()
        save()
        root:refresh(false)
    end

    local board = K.board(B, B, paint, onTap)

    local function newAndRefresh()
        newGame()
        updateStatus()
        save()
        root:refresh(true)
    end

    local row = K.row({
        { text = "New Game", callback = newAndRefresh },
        { text = "Size " .. size, callback = function()
            for i, s in ipairs(SIZE_ORDER) do
                if s == size then
                    size = SIZE_ORDER[i % #SIZE_ORDER + 1]
                    break
                end
            end
            K.setBtn(sizeBtn, "Size " .. size, false)
            newAndRefresh()
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    sizeBtn = row.buttons[2]

    root = K.root(L, {
        title = "Memory", status = status, board = board,
        rows = { row }, on_close = on_close,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
