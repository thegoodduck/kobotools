-- kobotools: Fractal (Mandelbrot explorer)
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
            background = Blitbuffer.ColorRGB32(213, 243, 243, 0xFF),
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
        background = Blitbuffer.ColorRGB32(0, 136, 136, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Fractal (Mandelbrot explorer) =====
local ffi = require("ffi")

local function now()
    local ok, socket = pcall(require, "socket")
    if ok and socket.gettime then return socket.gettime() end
    return os.clock()
end

local MAXIT_PRESETS = { 64, 128, 256 }
local START_W = 3.0
local MIN_W = 1e-12

-- Render rows [py0, py1) of a w x h view. Writes iteration counts to cnt and colours to pix.
-- block > 1: coarse pass, one sample per block x block square (replicated).
-- (kept free of closures / table lookups inside the loops so LuaJIT compiles it tightly)
local function renderRows(pix, cnt, pal, w, h, cx, cy, step, maxit, py0, py1, block)
    local x0 = cx - step * w * 0.5
    local y0 = cy + step * h * 0.5
    local half = block * 0.5
    for py = py0, py1 - 1, block do
        local ci = y0 - (py + half) * step
        local ci2 = ci * ci
        local bh = block
        if py + bh > h then bh = h - py end
        for px = 0, w - 1, block do
            local cr = x0 + (px + half) * step
            local n = 0
            -- cardioid / period-2 bulb: known interior, no iteration needed
            local xq = cr - 0.25
            local q = xq * xq + ci2
            if q * (q + xq) < 0.25 * ci2 or (cr + 1) * (cr + 1) + ci2 < 0.0625 then
                n = maxit
            else
                local zr, zi, zr2, zi2 = 0.0, 0.0, 0.0, 0.0
                while n < maxit and zr2 + zi2 <= 4.0 do
                    zi = 2.0 * zr * zi + ci
                    zr = zr2 - zi2 + cr
                    zr2 = zr * zr
                    zi2 = zi * zi
                    n = n + 1
                end
            end
            local c = pal[n]
            if block == 1 then
                local o = py * w + px
                cnt[o] = n
                pix[o] = c
            else
                local bw = block
                if px + bw > w then bw = w - px end
                for yy = 0, bh - 1 do
                    local o = (py + yy) * w + px
                    for xx = 0, bw - 1 do
                        cnt[o + xx] = n
                        pix[o + xx] = c
                    end
                end
            end
        end
    end
end

local function buildPalette(pal, maxit, colour)
    local function pack(r, g, b)
        return r + g * 256 + b * 65536 + 255 * 16777216
    end
    pal[0] = pack(255, 255, 255)
    local lm = math.log(maxit)
    for i = 1, maxit - 1 do
        local r, g, b
        if colour then
            local t = i / 28
            r = math.floor(127.5 + 127.5 * math.cos(6.2832 * t))
            g = math.floor(127.5 + 127.5 * math.cos(6.2832 * (t + 0.33)))
            b = math.floor(127.5 + 127.5 * math.cos(6.2832 * (t + 0.67)))
        else
            local v = math.floor(255 * (1 - (math.log(i) / lm) ^ 0.6) + 0.5)
            if v < 0 then v = 0 end
            r, g, b = v, v, v
        end
        pal[i] = pack(r, g, b)
    end
    pal[maxit] = pack(0, 0, 0)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fractal = function(on_close)
    local st = K.settings("fractal")
    local L = K.layout(2)
    local CW, CH = L.W - 2 * L.side, L.board
    CW = math.floor(CW / 4) * 4
    CH = math.floor(CH / 4) * 4
    local canvas_bb = Blitbuffer.new(CW, CH, Blitbuffer.TYPE_BBRGB32)
    canvas_bb:fill(WHITE)
    local pix = ffi.cast("uint32_t*", canvas_bb.data)
    local cnt = ffi.new("uint16_t[?]", CW * CH)
    local pal = ffi.new("uint32_t[?]", 260)

    local cx, cy, vw = -0.5, 0.0, START_W
    local maxit_idx, colour = 1, true
    if st then
        maxit_idx = st:readSetting("maxit_idx") or 1
        if maxit_idx < 1 or maxit_idx > #MAXIT_PRESETS then maxit_idx = 1 end
        colour = st:readSetting("colour") ~= false -- colour by default on the Kaleido screen
    end
    local maxit = MAXIT_PRESETS[maxit_idx]
    local gen = 0
    local render_time, rendering = nil, false
    local status = K.status(L.W, L.status, 30)
    local root, canvas, row2

    local function saveState()
        if not st then return end
        pcall(function()
            st:saveSetting("maxit_idx", maxit_idx)
            st:saveSetting("colour", colour)
            st:flush()
        end)
    end

    local function updateStatus(extra)
        local zoom = START_W / vw
        local zt
        if zoom >= 1e6 then zt = string.format("%.1e", zoom) else zt = string.format("%.0f", zoom) end
        local t = string.format("Zoom %sx   %s", zt, extra or (render_time and string.format("Rendered in %.2f s", render_time) or ""))
        status.set(t)
        UIManager:setDirty(status.widget, "ui")
    end

    local function canvasRect(y0, y1)
        local r = Geom:new{ x = canvas.dimen.x, y = canvas.dimen.y + (y0 or 0), w = CW, h = (y1 or CH) - (y0 or 0) }
        return r
    end

    local function recolour()
        buildPalette(pal, maxit, colour)
        for i = 0, CW * CH - 1 do pix[i] = pal[cnt[i]] end
    end

    local function startRender()
        gen = gen + 1
        local my = gen
        rendering = true
        buildPalette(pal, maxit, colour)
        local step = vw / CW
        local t0 = now()
        updateStatus("Rendering preview...")
        -- coarse pass (1/4 resolution)
        renderRows(pix, cnt, pal, CW, CH, cx, cy, step, maxit, 0, CH, 4)
        UIManager:setDirty(root, function() return "ui", canvasRect() end)
        local row = 0
        local last_refresh_row = 0
        local last_refresh_t = now()
        local function band()
            if my ~= gen then return end
            local tb = now()
            local from = row
            -- work in slices of about 0.35 s so taps / Exit stay responsive
            while row < CH and now() - tb < 0.35 do
                local to = math.min(CH, row + 16)
                renderRows(pix, cnt, pal, CW, CH, cx, cy, step, maxit, row, to, 1)
                row = to
            end
            if row >= CH then
                rendering = false
                render_time = now() - t0
                updateStatus()
                UIManager:setDirty(root, function() return "ui", canvasRect() end)
                return
            end
            updateStatus(string.format("Rendering %d%%...", math.floor(row * 100 / CH)))
            if now() - last_refresh_t > 1.5 then
                local r = canvasRect(last_refresh_row, row)
                UIManager:setDirty(root, function() return "fast", r end)
                last_refresh_row, last_refresh_t = row, now()
            end
            UIManager:nextTick(band)
        end
        UIManager:nextTick(band)
    end

    -- ----- canvas -----
    canvas = K.board(CW, CH, function(self, bb, x, y)
        bb:blitFrom(canvas_bb, x, y, 0, 0, CW, CH)
        bb:paintBorder(x - 3, y - 3, CW + 6, CH + 6, 3, BLACK)
    end, function(_, bx, by)
        if vw / 2 < MIN_W then
            updateStatus("Maximum zoom reached")
            return
        end
        local step = vw / CW
        cx = cx + (bx - CW / 2) * step
        cy = cy - (by - CH / 2) * step
        vw = vw / 2
        startRender()
    end)

    local fullw = L.W - 2 * L.side
    local function indent(r) return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r } end

    local function refreshIterButtons()
        for i, b in ipairs(row2.buttons) do
            if i <= 3 then K.setBtn(b, MAXIT_PRESETS[i] .. " it", i == maxit_idx) end
        end
        K.setBtn(row2.buttons[4], colour and "Colour" or "Grey", colour)
    end

    local row1 = K.row({
        { text = "Zoom out", callback = function()
            vw = math.min(START_W * 4, vw * 2)
            startRender()
        end },
        { text = "Reset", callback = function()
            cx, cy, vw = -0.5, 0.0, START_W
            startRender()
        end },
        { text = "Exit", callback = function() gen = gen + 1; root:exit() end },
    }, fullw, L.btn, L.gap, 32)

    local function setIter(i)
        if i == maxit_idx then return end
        maxit_idx = i
        maxit = MAXIT_PRESETS[i]
        saveState()
        refreshIterButtons()
        startRender()
    end
    row2 = K.row({
        { text = "64 it", callback = function() setIter(1) end },
        { text = "128 it", callback = function() setIter(2) end },
        { text = "256 it", callback = function() setIter(3) end },
        { text = "Grey", callback = function()
            colour = not colour
            saveState()
            gen = gen + 1 -- stop a running full pass, then redraw from stored counts
            refreshIterButtons()
            if rendering then
                startRender()
            else
                recolour()
                UIManager:setDirty(root, "ui")
            end
        end },
    }, fullw, L.btn, L.gap, 30)

    root = K.root(L, {
        title = "Fractal", status = status, board = canvas,
        rows = { indent(row1), indent(row2) },
        on_close = function() gen = gen + 1; if on_close then on_close() end end,
    })
    refreshIterButtons()
    status.set("Tap the image to zoom in 2x")
    UIManager:show(root)
    root:refresh(true)
    UIManager:nextTick(startRender)
end

return WidgetContainer:extend{ name = "kt_fractal", is_doc_only = false }
