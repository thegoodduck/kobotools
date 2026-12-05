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
-- ===== Tower of Hanoi =====
local MINN, MAXN = 3, 8

local function optimal(n) return math.floor(2 ^ n) - 1 end

local function num(x) return type(x) == "number" and x or 0 end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hanoi = function(on_close)
    local st = K.settings("hanoi")
    local n, pegs, moves, sel, solved = 3, nil, 0, nil, false
    local best = {}
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local bw, bh = L.W - 2 * L.side, L.board
    local slot = math.floor(bw / 3)
    local u = L.u
    local root

    local function fresh()
        pegs = { {}, {}, {} }
        for d = n, 1, -1 do table.insert(pegs[1], d) end -- largest disk at the bottom
        moves, sel, solved = 0, nil, false
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("n", n)
            st:saveSetting("pegs", pegs)
            st:saveSetting("moves", moves)
            st:saveSetting("solved", solved)
            st:saveSetting("best", best)
            st:flush()
        end)
    end

    if st then
        local sn = st:readSetting("n")
        if type(sn) == "number" and sn >= MINN and sn <= MAXN then n = sn end
        local bs = st:readSetting("best")
        if type(bs) == "table" then best = bs end
        local p = st:readSetting("pegs")
        local count = 0
        if type(p) == "table" and #p == 3 then
            for i = 1, 3 do
                if type(p[i]) == "table" then count = count + #p[i] end
            end
        end
        if count == n then
            pegs = p
            moves = num(st:readSetting("moves"))
            solved = st:readSetting("solved") == true
        end
    end
    if not pegs then fresh() end

    local function updateStatus(msg)
        local t
        if msg then
            t = msg
        elseif solved then
            t = string.format("Solved in %d moves%s   Best %d", moves, moves == optimal(n) and " - PERFECT" or "", best[tostring(n)] or moves)
        elseif sel then
            t = string.format("From peg %d - tap the destination peg", sel)
        else
            local b = best[tostring(n)]
            t = string.format("Disks %d   Moves %d/%d   Best %s", n, moves, optimal(n), b and tostring(b) or "-")
        end
        status.set(t)
    end

    -- undo moves (not the picking of a disk); history is per game
    local U = require("ktkit").undo(function() return { pegs = pegs, moves = moves } end, 500,
        function(t) pegs, moves, sel = t.pegs, t.moves, nil end)
    local onTap
    onTap = U.wrap(function(_, bx, by)
        if solved then return end
        local p = math.floor(bx / slot) + 1
        if p < 1 or p > 3 then return end
        if sel == nil then
            if #pegs[p] > 0 then
                sel = p
                updateStatus(); root:refresh()
            else
                updateStatus("That peg is empty"); root:refresh()
            end
            return
        end
        if sel == p then
            sel = nil
            updateStatus(); root:refresh()
            return
        end
        local src, dst = pegs[sel], pegs[p]
        local disk = src[#src]
        if #dst > 0 and dst[#dst] < disk then
            sel = nil
            updateStatus("Not allowed: a larger disk cannot go on a smaller one")
            root:refresh()
            return
        end
        table.remove(src)
        table.insert(dst, disk)
        moves = moves + 1
        sel = nil
        if #pegs[3] == n then
            solved = true
            local k = tostring(n)
            if not best[k] or moves < best[k] then best[k] = moves end
            updateStatus()
            save()
            root:refresh(true)
            return
        end
        updateStatus(); save(); root:refresh()
    end)

    local function paint(self, bb, x, y)
        local baseY = y + bh - math.floor(40 * u)
        local topY = y + math.floor(30 * u)
        if sel then
            bb:paintRect(x + (sel - 1) * slot + math.floor(10 * u), y, slot - math.floor(20 * u), bh, Blitbuffer.COLOR_GRAY_E)
        end
        -- disks as thick as the pegs allow (few disks were thin slivers at the foot of tall pegs)
        local dh = math.max(math.floor(58 * u), math.min(math.floor(130 * u), math.floor((baseY - topY) / (n + 1))))
        local maxw = slot - math.floor(40 * u)
        local minw = math.floor(70 * u)
        for p = 1, 3 do
            local cx = x + (p - 1) * slot + math.floor(slot / 2)
            bb:paintRect(cx - math.floor(10 * u), topY, math.floor(20 * u), baseY - topY, BLACK)
            for k, d in ipairs(pegs[p]) do
                local w = minw + math.floor((maxw - minw) * (d - 1) / math.max(1, n - 1))
                local dy = baseY - k * dh
                local KK = package.loaded["ktkit"]
                if KK then KK.rrect(bb, cx - math.floor(w / 2), dy, w, dh - math.floor(8 * u), KK.SEQ[(d - 1) % #KK.SEQ + 1], math.floor(dh / 5))
                    KK.border(bb, cx - math.floor(w / 2), dy, w, dh - math.floor(8 * u), 3, BLACK, math.floor(dh / 5))
                else bb:paintRect(cx - math.floor(w / 2), dy, w, dh - math.floor(8 * u),
                    (d % 2 == 0) and Blitbuffer.COLOR_GRAY_5 or BLACK) end
            end
        end
        bb:paintRect(x + math.floor(10 * u), baseY, bw - math.floor(20 * u), math.floor(20 * u), BLACK)
    end

    local board = K.board(bw, bh, paint, onTap)

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local function setN(v)
        n = v
        fresh(); U.reset(); updateStatus(); save(); root:refresh(true)
    end
    local row1 = K.row({
        { text = "Disks -", callback = function() if n > MINN then setN(n - 1) end end },
        { text = "Disks +", callback = function() if n < MAXN then setN(n + 1) end end },
        { text = "New Game", callback = function() setN(n) end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    local row2 = K.row({
        { text = "↶ Undo", callback = function()
            if solved or not U.pop() then updateStatus(solved and "Solved! Tap New Game to play again" or "Nothing to undo")
            else updateStatus(); save() end
            root:refresh() end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Tower of Hanoi", status = status, board = board,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_hanoi", is_doc_only = false }
