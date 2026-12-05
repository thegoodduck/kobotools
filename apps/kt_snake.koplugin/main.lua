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
-- ===== Snake (turn based) =====
local GRID = 16
local DIRS = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local SWIPE = { north = "up", south = "down", west = "left", east = "right" }

-- a row of three buttons with optional spacers (nil) in the middle of the d-pad
local function dpadRow(specs, total_w, h, gap)
    local bw = math.floor((total_w - 2 * gap) / 3)
    local hg = HorizontalGroup:new{}
    for i = 1, 3 do
        local sp = specs[i]
        if sp then
            hg[#hg + 1] = Button:new{
                text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
                bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(6),
                text_font_size = K.fs(44), text_font_bold = true, callback = sp.callback,
            }
        else
            hg[#hg + 1] = HorizontalSpan:new{ width = bw }
        end
        if i < 3 then hg[#hg + 1] = HorizontalSpan:new{ width = gap } end
    end
    return hg
end

local function num(x) return type(x) == "number" and x or 0 end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.snake = function(on_close)
    local st = K.settings("snake")
    local body, food, score, best, over, msg = nil, nil, 0, 0, false, nil
    local L = K.layout(3)
    local status = K.status(L.W, L.status, 38)
    local cell = math.floor(L.board / GRID)
    local bs = cell * GRID
    local root

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("body", body)
            st:saveSetting("food", food)
            st:saveSetting("score", score)
            st:saveSetting("best", best)
            st:saveSetting("over", over)
            st:flush()
        end)
    end

    local function placeFood()
        local occ = {}
        for _, s in ipairs(body) do occ[s.x * 100 + s.y] = true end
        local free = {}
        for x = 1, GRID do
            for y = 1, GRID do
                if not occ[x * 100 + y] then free[#free + 1] = { x = x, y = y } end
            end
        end
        food = #free > 0 and free[math.random(#free)] or nil
    end

    local function reset()
        body = { { x = 8, y = 8 }, { x = 7, y = 8 }, { x = 6, y = 8 } }
        score, over, msg = 0, false, nil
        placeFood()
    end

    local function updateStatus()
        local t
        if over then
            t = string.format("Game over!  Score %d   Best %d", score, best)
        elseif msg then
            t = msg
        else
            t = string.format("Score %d   Best %d   · tap the board or swipe to move", score, best)
        end
        status.set(t)
    end

    if st then
        local b = st:readSetting("body")
        local f = st:readSetting("food")
        if type(b) == "table" and #b >= 2 then
            body = b
            food = type(f) == "table" and f or nil
            score = num(st:readSetting("score"))
            over = st:readSetting("over") == true
        end
        best = num(st:readSetting("best"))
    end
    if not body then reset() end

    local function step(name)
        if over then return end
        local d = DIRS[name]
        local h = body[1]
        msg = nil
        if #body > 1 and h.x + d[1] == body[2].x and h.y + d[2] == body[2].y then
            msg = "Can't turn back into yourself"
            updateStatus(); root:refresh()
            return
        end
        local nh = { x = h.x + d[1], y = h.y + d[2] }
        local eat = food ~= nil and nh.x == food.x and nh.y == food.y
        local dead = nh.x < 1 or nh.x > GRID or nh.y < 1 or nh.y > GRID
        local nb = { nh }
        local keep = eat and #body or #body - 1 -- the tail moves away unless we eat
        for i = 1, keep do nb[#nb + 1] = body[i] end
        if not dead then
            for i = 2, #nb do
                if nb[i].x == nh.x and nb[i].y == nh.y then dead = true; break end
            end
        end
        if dead then
            over = true
        else
            body = nb
            if eat then
                score = score + 1
                placeFood()
                if not food then over = true; msg = "Board full - you win!" end
            end
        end
        if over then
            if score > best then best = score end
        end
        updateStatus(); save(); root:refresh(over)
    end

    local bsz = bs
    local function paint(self, bb, x, y)
        bb:paintBorder(x, y, bsz, bsz, 4, BLACK)
        local pad = math.floor(cell * 0.12)
        local w = cell - 2 * pad
        for i, s in ipairs(body) do
            local px, py = x + (s.x - 1) * cell + pad, y + (s.y - 1) * cell + pad
            local KK = package.loaded["ktkit"]
            if KK then KK.fill(bb, px, py, w, w, i == 1 and KK.C.green or KK.C.lime)
            else bb:paintRect(px, py, w, w, i == 1 and BLACK or Blitbuffer.COLOR_GRAY_5) end
        end
        if food then
            local cx = x + (food.x - 1) * cell + math.floor(cell / 2)
            local cy = y + (food.y - 1) * cell + math.floor(cell / 2)
            local KK = package.loaded["ktkit"]
            if KK then KK.circle(bb, cx, cy, math.floor(cell * 0.3), KK.C.red) else bb:paintCircle(cx, cy, math.floor(cell * 0.3), BLACK) end
        end
        if over then
            local ow, oh = math.floor(bsz * 0.7), math.floor(bsz * 0.2)
            local ox, oy = x + math.floor((bsz - ow) / 2), y + math.floor((bsz - oh) / 2)
            bb:paintRect(ox, oy, ow, oh, WHITE)
            bb:paintBorder(ox, oy, ow, oh, 4, BLACK)
            K.drawText(bb, "GAME OVER", 64, ox, oy, ow, oh, false, true)
        end
    end

    -- tap the board to steer: one step toward the tapped spot, along whichever axis is further from the head
    local function onTap(_, tx, ty)
        if over or not body[1] then return end
        local hx, hy = (body[1].x - 0.5) * cell, (body[1].y - 0.5) * cell
        local dx, dy = tx - hx, ty - hy
        if math.abs(dx) < cell / 2 and math.abs(dy) < cell / 2 then return end
        if math.abs(dx) >= math.abs(dy) then step(dx > 0 and "right" or "left") else step(dy > 0 and "down" or "up") end
    end
    local board = K.board(bs, bs, paint, onTap)

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local rowUp = dpadRow({ nil, { text = "Up", callback = function() step("up") end }, nil },
        L.W - 2 * L.side, L.btn, L.gap)
    local rowMid = dpadRow({
        { text = "Left", callback = function() step("left") end },
        { text = "Down", callback = function() step("down") end },
        { text = "Right", callback = function() step("right") end },
    }, L.W - 2 * L.side, L.btn, L.gap)
    local rowCtl = K.row({
        { text = "New Game", callback = function()
            reset(); updateStatus(); save(); root:refresh(true)
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Snake", status = status, board = board,
        rows = { indent(rowUp), indent(rowMid), indent(rowCtl) },
        on_close = on_close,
        on_swipe = function(dir)
            local d = SWIPE[dir]
            if d then step(d) end
        end,
    })
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_snake", is_doc_only = false }
