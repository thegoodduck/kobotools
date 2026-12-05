-- kobotools: Sketch (drawing pad)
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

-- ===== Sketch =====
local lfs = require("libs/libkoreader-lfs")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local Menu = require("ui/widget/menu")

local function isDir(p) return lfs.attributes(p, "mode") == "directory" end

local function sketchDir()
    local KT = package.loaded["kt_common"]
    local d
    if isDir("/mnt/onboard") then
        d = "/mnt/onboard/Sketches"
        if not isDir(d) then lfs.mkdir(d) end
    else
        d = KT.dataDir("sketch")
    end
    return d
end

local PENS = { { name = "Thin", r = 2 }, { name = "Medium", r = 5 }, { name = "Thick", r = 11 } }
local ERASER_R = 24
local MAX_UNDO = 8

-- precomputed scanline half-widths for filled discs
local discs = {}
local function disc(r)
    local d = discs[r]
    if not d then
        d = {}
        for dy = -r, r do d[dy] = math.floor(math.sqrt(r * r - dy * dy) + 0.5) end
        discs[r] = d
    end
    return d
end

local function stamp(bb, x, y, r, color)
    -- colour pens: paintRect would reduce RGB to grey, so use the RGB32 variant
    local rect = Blitbuffer.isColor8(color) and bb.paintRect or bb.paintRectRGB32
    if r <= 1 then
        rect(bb, x - 1, y - 1, 3, 3, color)
        return
    end
    local d = disc(r)
    for dy = -r, r do
        local hw = d[dy]
        rect(bb, x - hw, y + dy, 2 * hw + 1, 1, color)
    end
end
local PEN_COLORS = { { "Black", BLACK }, { "Red", Blitbuffer.ColorRGB32(0xE0, 0x20, 0x20, 0xFF) }, { "Blue", Blitbuffer.ColorRGB32(0x20, 0x50, 0xD0, 0xFF) },
    { "Green", Blitbuffer.ColorRGB32(0x20, 0xA0, 0x30, 0xFF) }, { "Orange", Blitbuffer.ColorRGB32(0xF0, 0x80, 0x10, 0xFF) }, { "Purple", Blitbuffer.ColorRGB32(0x80, 0x30, 0xC0, 0xFF) },
    { "Brown", Blitbuffer.ColorRGB32(0x8B, 0x50, 0x20, 0xFF) }, { "Pink", Blitbuffer.ColorRGB32(0xE0, 0x40, 0x90, 0xFF) } }

-- draw a segment by stamping discs; returns nothing
local function segment(bb, x0, y0, x1, y1, r, color)
    local dx, dy = x1 - x0, y1 - y0
    local dist = math.sqrt(dx * dx + dy * dy)
    local step = math.max(1, math.floor(r * 0.6))
    local n = math.max(1, math.ceil(dist / step))
    for i = 0, n do
        stamp(bb, math.floor(x0 + dx * i / n + 0.5), math.floor(y0 + dy * i / n + 0.5), r, color)
    end
end

local function fmtDate(t) return os.date("%Y-%m-%d %H:%M", t) end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sketch = function(on_close)
    local L = K.layout(2)
    local CW, CH = L.W - 2 * L.side, L.board
    local canvas_bb = Blitbuffer.new(CW, CH, Blitbuffer.TYPE_BBRGB32)
    canvas_bb:fill(WHITE)
    local pen, eraser = 2, false
    local pcol = 1
    local undo = {}
    local strokes = 0
    local drawing, lx, ly = false, 0, 0
    local bx0, by0, bx1, by1 -- dirty bbox of current stroke (canvas coords)
    local status = K.status(L.W, L.status, 36)
    local root, canvas, btns_tool

    local function radius() return eraser and ERASER_R or PENS[pen].r end
    local function updateStatus(msg)
        status.set(msg or string.format("%s   Strokes %d   Undo %d", eraser and "Eraser" or (PENS[pen].name .. " " .. PEN_COLORS[pcol][1] .. " pen"),
            strokes, #undo))
    end

    local function pushUndo()
        local s = Blitbuffer.new(CW, CH, Blitbuffer.TYPE_BBRGB32)
        s:blitFrom(canvas_bb)
        undo[#undo + 1] = s
        if #undo > MAX_UNDO then
            local old = table.remove(undo, 1)
            old:free()
        end
    end

    local function dirty(x0, y0, x1, y1, mode)
        local r = radius() + 2
        local gx, gy = canvas.dimen.x, canvas.dimen.y
        x0, y0 = math.max(0, x0 - r), math.max(0, y0 - r)
        x1, y1 = math.min(CW, x1 + r + 1), math.min(CH, y1 + r + 1)
        local rect = Geom:new{ x = gx + x0, y = gy + y0, w = x1 - x0, h = y1 - y0 }
        UIManager:setDirty(root, function() return mode, rect end)
    end

    local function clampPt(p)
        local x, y = p.x - canvas.dimen.x, p.y - canvas.dimen.y
        return math.max(0, math.min(CW - 1, x)), math.max(0, math.min(CH - 1, y))
    end

    local function extend(x, y)
        local color = eraser and WHITE or PEN_COLORS[pcol][2]
        local r = radius()
        segment(canvas_bb, lx, ly, x, y, r, color)
        local a, b = math.min(lx, x), math.min(ly, y)
        local c, d = math.max(lx, x), math.max(ly, y)
        bx0, by0 = math.min(bx0, a), math.min(by0, b)
        bx1, by1 = math.max(bx1, c), math.max(by1, d)
        lx, ly = x, y
        dirty(a, b, c, d, "fast")
    end

    local function beginStroke(x, y)
        pushUndo()
        drawing = true
        lx, ly = x, y
        bx0, by0, bx1, by1 = x, y, x, y
        stamp(canvas_bb, x, y, radius(), eraser and WHITE or BLACK)
        dirty(x, y, x, y, "fast")
    end

    local function endStroke()
        if not drawing then return end
        drawing = false
        strokes = strokes + 1
        updateStatus()
        dirty(bx0, by0, bx1, by1, "ui")
        UIManager:setDirty(status.widget, "ui")
    end

    -- ----- canvas widget -----
    canvas = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = CW, h = CH } }
    local screen_range = Geom:new{ x = 0, y = 0, w = L.W, h = L.H }
    canvas.ges_events = {
        CvTouch = { GestureRange:new{ ges = "touch", range = function() return canvas.dimen end } },
        CvPan = { GestureRange:new{ ges = "pan", range = screen_range } },
        CvHoldPan = { GestureRange:new{ ges = "hold_pan", range = screen_range } },
        CvPanRel = { GestureRange:new{ ges = "pan_release", range = screen_range } },
        CvHoldRel = { GestureRange:new{ ges = "hold_release", range = screen_range } },
        CvHoldPanRel = { GestureRange:new{ ges = "hold_pan_release", range = screen_range } },
        CvSwipe = { GestureRange:new{ ges = "swipe", range = screen_range } },
        CvMultiSwipe = { GestureRange:new{ ges = "multiswipe", range = screen_range } },
        CvTap = { GestureRange:new{ ges = "tap", range = function() return canvas.dimen end } },
        CvHold = { GestureRange:new{ ges = "hold", range = function() return canvas.dimen end } },
    }
    function canvas:getSize() return Geom:new{ w = CW, h = CH } end
    function canvas:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        bb:blitFrom(canvas_bb, x, y, 0, 0, CW, CH)
        bb:paintBorder(x - 3, y - 3, CW + 6, CH + 6, 3, BLACK)
    end
    function canvas:onCvTouch(_, ges)
        if drawing then endStroke() end
        beginStroke(clampPt(ges.pos))
        return true
    end
    local function move(_, _, ges)
        if drawing then extend(clampPt(ges.pos)) end
        return true
    end
    canvas.onCvPan = move
    canvas.onCvHoldPan = move
    local function finish(_, _, ges)
        if drawing then
            -- fast flick: swipe/multiswipe report the lift point separately
            if ges and ges.end_pos then extend(clampPt(ges.end_pos))
            elseif ges and ges.pos and ges.ges ~= "tap" and ges.ges ~= "hold" then extend(clampPt(ges.pos)) end
            endStroke()
        end
        return true
    end
    canvas.onCvPanRel = finish
    canvas.onCvHoldRel = finish
    canvas.onCvHoldPanRel = finish
    canvas.onCvSwipe = finish
    canvas.onCvMultiSwipe = finish
    function canvas:onCvTap() if drawing then endStroke() end return true end
    function canvas:onCvHold() return true end

    -- ----- toolbar -----
    local function setTool(p, e)
        pen, eraser = p, e
        for i, b in ipairs(btns_tool.buttons) do
            K.setBtn(b, b.text_orig or ("" .. i), (e and i == 4) or (not e and i == p))
        end
        updateStatus()
        root:refresh()
    end

    local function undoLast()
        local s = table.remove(undo)
        if not s then updateStatus("Nothing to undo") UIManager:setDirty(status.widget, "ui") return end
        canvas_bb:blitFrom(s)
        s:free()
        strokes = math.max(0, strokes - 1)
        updateStatus()
        UIManager:setDirty(root, "ui")
    end

    local function clearAll()
        pushUndo()
        canvas_bb:fill(WHITE)
        strokes = 0
        updateStatus("Cleared (Undo restores)")
        UIManager:setDirty(root, "full")
    end

    local function save()
        local dir = sketchDir()
        local path = dir .. "/" .. os.date("sketch_%Y%m%d_%H%M%S.png")
        local ok, err = pcall(function() canvas_bb:writePNG(path) end)
        if ok and lfs.attributes(path, "mode") == "file" then
            UIManager:show(InfoMessage:new{ text = "Saved:\n" .. path, timeout = 4 })
        else
            UIManager:show(InfoMessage:new{ text = "Save failed: " .. tostring(err) })
        end
    end

    local function loadFile(path)
        local RenderImage = require("ui/renderimage")
        local img = RenderImage:renderImageFile(path, false)
        if not img then UIManager:show(InfoMessage:new{ text = "Cannot read image" }) return end
        pushUndo()
        local iw, ih = img:getWidth(), img:getHeight()
        local sc = math.min(CW / iw, CH / ih)
        local tw, th = math.floor(iw * sc), math.floor(ih * sc)
        if tw ~= iw or th ~= ih then img = RenderImage:scaleBlitBuffer(img, tw, th, true) end
        canvas_bb:fill(WHITE)
        canvas_bb:blitFrom(img, math.floor((CW - tw) / 2), math.floor((CH - th) / 2), 0, 0, tw, th)
        img:free()
        strokes = 0
        updateStatus("Loaded " .. path:match("[^/]+$"))
        UIManager:setDirty(root, "full")
    end

    local function openList()
        local dir = sketchDir()
        local files = {}
        for f in lfs.dir(dir) do
            if f:lower():match("%.png$") then
                local p = dir .. "/" .. f
                files[#files + 1] = { name = f, path = p, mtime = lfs.attributes(p, "modification") or 0 }
            end
        end
        table.sort(files, function(a, b) return a.mtime > b.mtime end)
        if #files == 0 then
            UIManager:show(InfoMessage:new{ text = "No saved sketches in\n" .. dir, timeout = 4 })
            return
        end
        local menu
        local items = {}
        for _, f in ipairs(files) do
            items[#items + 1] = {
                text = f.name:gsub("%.png$", ""), mandatory = fmtDate(f.mtime),
                callback = function()
                    local dlg
                    dlg = ButtonDialog:new{
                        title = f.name, title_align = "center",
                        buttons = {
                            {{ text = "Load into canvas", callback = function()
                                UIManager:close(dlg); UIManager:close(menu); loadFile(f.path) end }},
                            {{ text = "Delete", callback = function()
                                UIManager:close(dlg)
                                UIManager:show(ConfirmBox:new{ text = "Delete " .. f.name .. "?", ok_text = "Delete",
                                    ok_callback = function()
                                        os.remove(f.path)
                                        UIManager:close(menu)
                                        openList()
                                    end })
                            end }},
                            {{ text = "Cancel", callback = function() UIManager:close(dlg) end }},
                        },
                    }
                    UIManager:show(dlg)
                end,
            }
        end
        menu = Menu:new{
            title = "Saved sketches", item_table = items, width = L.W, height = L.H,
            is_borderless = true, is_popout = false, is_enable_shortcut = false,
            items_per_page = 9, covers_fullscreen = true,
            close_callback = function() UIManager:setDirty(root, "full") end,
        }
        UIManager:show(menu)
    end

    local fullw = L.W - 2 * L.side
    local function indent(r) return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r } end
    local row1 = K.row({
        { text = "Thin", callback = function() setTool(1, false) end },
        { text = "Medium", callback = function() setTool(2, false) end },
        { text = "Thick", callback = function() setTool(3, false) end },
        { text = "Eraser", callback = function() setTool(pen, true) end },
        { text = "Colour", callback = function() pcol = pcol % #PEN_COLORS + 1; setTool(pen, false) end },
    }, fullw, L.btn, L.gap, 32)
    btns_tool = row1
    for i, b in ipairs(row1.buttons) do b.text_orig = ({ "Thin", "Medium", "Thick", "Eraser", "Colour" })[i] end
    local row2 = K.row({
        { text = "Undo", callback = undoLast },
        { text = "Clear", callback = clearAll },
        { text = "Save", callback = save },
        { text = "Open", callback = openList },
        { text = "Exit", callback = function() root:exit() end },
    }, fullw, L.btn, L.gap, 28)

    root = K.root(L, {
        title = "Sketch", status = status, board = canvas,
        rows = { indent(row1), indent(row2) }, on_close = on_close,
    })
    setTool(pen, false)
    updateStatus()
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_sketch", is_doc_only = false }
