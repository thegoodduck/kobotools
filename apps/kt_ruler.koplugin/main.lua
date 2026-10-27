-- kobotools: on-screen ruler
-- Metric scale (cm with mm ticks) down the left edge, inches with 1/16 ticks down the right edge,
-- both starting at the top of the screen. A protractor view draws a 0-180 degree semicircle.
-- Physical scale = Screen:getDPI() * calibration factor; the factor is saved in KT.dataDir("ruler")
-- and set by matching a credit-card-width (85.60 mm) bar.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

local MM_PER_IN = 25.4
local CARD_MM = 85.60

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ruler = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Device = require("device")
    local Geom = require("ui/geometry")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local UIManager = require("ui/uimanager")
    local TextWidget = require("ui/widget/textwidget")
    local Blitbuffer = require("ffi/blitbuffer")
    local Screen = Device.screen
    local floor = math.floor

    local BLACK, WHITE, GRAY = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_GRAY_9
    local LGRAY = Blitbuffer.COLOR_GRAY_C

    local SW, SH = Screen:getWidth(), Screen:getHeight()
    local dpi = tonumber(Screen:getDPI()) or 300
    if dpi < 50 then dpi = 300 end

    local settings = UI.settings(KT, "ruler")
    local scale = tonumber(settings:readSetting("scale")) or 1.0
    if scale < 0.5 or scale > 2.0 then scale = 1.0 end
    local mode = "ruler" -- "ruler" | "proto" | "calib"
    local draft = scale   -- scale being edited in calibration mode
    local self_w

    local function pxPerMm(s) return dpi * (s or scale) / MM_PER_IN end
    -- largest scale for which the credit-card bar still fits on screen
    local function maxScale() return (SW - 20) / (CARD_MM * dpi / MM_PER_IN) end

    local function saveScale()
        settings:saveSetting("scale", scale)
        settings:flush()
    end

    -- cached text widgets
    local tcache = {}
    local function twidget(str, size, bold, color)
        local key = str .. "|" .. size .. "|" .. (bold and 1 or 0) .. "|" .. (color and "g" or "b")
        local tw = tcache[key]
        if not tw then
            tw = TextWidget:new{ text = str, face = UI.face(size), bold = bold, fgcolor = color or BLACK, padding = 0 }
            tcache[key] = tw
        end
        return tw
    end
    -- draw text with the given anchor: "l" left, "c" centre, "r" right of x; vertically centred on y
    local function put(bb, str, size, x, y, anchor, bold, color)
        local tw = twidget(str, size, bold, color)
        local s = tw:getSize()
        local px = x
        if anchor == "c" then px = x - floor(s.w / 2) elseif anchor == "r" then px = x - s.w end
        tw:paintTo(bb, px, y - floor(s.h / 2))
    end
    local function rect(bb, x, y, w, h, c)
        bb:paintRect(floor(x), floor(y), math.max(1, floor(w)), math.max(1, floor(h)), c or BLACK)
    end
    local function line(bb, x1, y1, x2, y2, t, c)
        local dx, dy = x2 - x1, y2 - y1
        local n = math.max(math.abs(dx), math.abs(dy), 1)
        local half = floor(t / 2)
        for i = 0, n do
            bb:paintRect(floor(x1 + dx * i / n) - half, floor(y1 + dy * i / n) - half, t, t, c or BLACK)
        end
    end

    ---------------------------------------------------------------- painting
    local function paintMetric(bb)
        local ppmm = pxPerMm()
        local mm = 0
        while true do
            local y = floor(mm * ppmm + 0.5)
            if y > SH then break end
            local len, th = 28, 2
            if mm % 10 == 0 then len, th = 84, 4
            elseif mm % 5 == 0 then len, th = 52, 3 end
            rect(bb, 0, y - floor(th / 2), len, th)
            if mm % 10 == 0 and mm > 0 then
                put(bb, tostring(floor(mm / 10)), 20, len + 10, y, "l", true)
            end
            mm = mm + 1
        end
        put(bb, "0 cm", 20, 94, 22, "l", true)
    end

    local function paintInches(bb)
        local ppin = pxPerMm() * MM_PER_IN
        local k = 0
        while true do
            local y = floor(k * ppin / 16 + 0.5)
            if y > SH then break end
            local len, th = 22, 2
            if k % 16 == 0 then len, th = 90, 4
            elseif k % 8 == 0 then len, th = 66, 3
            elseif k % 4 == 0 then len, th = 46, 3
            elseif k % 2 == 0 then len, th = 32, 2 end
            rect(bb, SW - len, y - floor(th / 2), len, th)
            if k % 16 == 0 then
                put(bb, k == 0 and "0 in" or tostring(floor(k / 16)), 20, SW - len - 10, k == 0 and 22 or y, "r", true)
            end
            k = k + 1
        end
            end

    local function centreInfo(bb, top)
        local ppmm = pxPerMm()
        put(bb, "Ruler", 34, SW / 2, top, "c", true)
        put(bb, "Left: cm and mm", 20, SW / 2, top + 62, "c", false, GRAY)
        put(bb, "Right: inches, 1/16 steps", 20, SW / 2, top + 100, "c", false, GRAY)
        put(bb, string.format("Screen %.1f x %.1f mm", SW / ppmm, SH / ppmm), 20, SW / 2, top + 160, "c")
        put(bb, string.format("%.2f x %.2f in", SW / ppmm / MM_PER_IN, SH / ppmm / MM_PER_IN), 20, SW / 2, top + 198, "c")
        put(bb, string.format("%d dpi x scale %.3f", dpi, scale), 20, SW / 2, top + 250, "c", false, GRAY)
    end

    local function paintProtractor(bb)
        local cx, cy, R = floor(SW / 2), 1030, 480
        -- outer arc
        for a = 0, 1800 do
            local th = math.rad(a / 10)
            bb:paintRect(floor(cx + R * math.cos(th)) - 1, floor(cy - R * math.sin(th)) - 1, 3, 3, BLACK)
        end
        -- baseline
        line(bb, cx - R - 20, cy, cx + R + 20, cy, 3)
        -- 90 degree guide
        line(bb, cx, cy, cx, cy - R + 150, 1, LGRAY)
        -- centre cross
        line(bb, cx - 16, cy, cx + 16, cy, 3)
        line(bb, cx, cy - 16, cx, cy + 16, 3)
        for d = 0, 180 do
            local th = math.rad(d)
            local c, s = math.cos(th), math.sin(th)
            local len, t = 14, 2
            if d % 10 == 0 then len, t = 46, 4 elseif d % 5 == 0 then len, t = 30, 3 end
            line(bb, cx + R * c, cy - R * s, cx + (R - len) * c, cy - (R - len) * s, t)
            if d % 10 == 0 then
                put(bb, tostring(d), 19, cx + (R - 80) * c, cy - (R - 80) * s, "c", true)
                if d > 0 and d < 180 then put(bb, tostring(180 - d), 16, cx + (R - 128) * c, cy - (R - 128) * s, "c", false, GRAY) end
            end
        end
        put(bb, "Protractor", 34, SW / 2, 120, "c", true)
        put(bb, "Outer: 0 at right. Inner: 0 at left.", 20, SW / 2, 185, "c", false, GRAY)
        put(bb, "Centre mark on the vertex, baseline along one arm", 18, SW / 2, 225, "c", false, GRAY)
    end

    local function paintCalib(bb)
        local ppmm = pxPerMm(draft)
        local w = floor(CARD_MM * ppmm + 0.5)
        local x0 = floor((SW - w) / 2)
        put(bb, "Calibrate", 34, SW / 2, 90, "c", true)
        put(bb, "Hold a credit card (85.60 mm wide) against", 20, SW / 2, 170, "c")
        put(bb, "the bar. Adjust until both ends match.", 20, SW / 2, 208, "c")
        local y = 420
        rect(bb, x0, y - 4, w, 8)
        rect(bb, x0 - 3, y - 150, 6, 300)
        rect(bb, x0 + w - 3, y - 150, 6, 300)
        put(bb, "85.60 mm", 24, SW / 2, y - 60, "c", true)
        put(bb, string.format("Scale %.3f  (%d dpi)", draft, dpi), 24, SW / 2, 640, "c", true)
        put(bb, string.format("Bar width %d px = %.1f mm", w, w / (dpi / MM_PER_IN)), 18, SW / 2, 690, "c", false, GRAY)
    end

    ---------------------------------------------------------------- widget
    local App = InputContainer:extend{ covers_fullscreen = true }
    function App:init()
        self.dimen = Geom:new{ x = 0, y = 0, w = SW, h = SH }
        self.btn_pos = {}
        self:setMode(mode)
    end

    function App:setMode(m)
        mode = m
        for i = #self, 1, -1 do self[i] = nil end
        self.btn_pos = {}
        local function add(text, x, y, w, h, cb, o)
            o = o or {}
            local b = UI.btn{ text = text, w = w, h = h, size = o.size or 24, dark = o.dark, cb = cb }
            table.insert(self, b)
            table.insert(self.btn_pos, { x, y })
        end
        local function exit() self:exit() end
        if m == "ruler" or m == "proto" then
            local bw, gap, x0, y = 260, 12, 150, 1290
            add(m == "ruler" and "Protractor" or "Ruler", x0, y, bw, 100,
                function() self:setMode(m == "ruler" and "proto" or "ruler"); self:refresh() end)
            add("Calibrate", x0 + bw + gap, y, bw, 100,
                function() draft = scale; self:setMode("calib"); self:refresh() end)
            add("Exit", x0 + 2 * (bw + gap), y, bw, 100, exit, { dark = true })
        else
            local gap, x0, bw = 14, 40, floor((SW - 80 - 3 * 14) / 4)
            local function step(f)
                return function()
                    draft = math.max(0.5, math.min(maxScale(), draft * f))
                    self:refresh()
                end
            end
            add("-1%", x0, 790, bw, 110, step(0.99))
            add("-0.1%", x0 + (bw + gap), 790, bw, 110, step(0.999))
            add("+0.1%", x0 + 2 * (bw + gap), 790, bw, 110, step(1.001))
            add("+1%", x0 + 3 * (bw + gap), 790, bw, 110, step(1.01))
            local bw3 = floor((SW - 80 - 2 * 14) / 3)
            add("Reset", x0, 930, bw3, 110, function() draft = 1.0; self:refresh() end)
            add("Save", x0 + bw3 + gap, 930, bw3, 110, function()
                scale = draft; saveScale()
                self:setMode("ruler"); self:refresh()
                UI.info(string.format("Saved scale %.3f", scale), 2)
            end, { dark = true })
            add("Cancel", x0 + 2 * (bw3 + gap), 930, bw3, 110,
                function() self:setMode("ruler"); self:refresh() end)
        end
    end

    function App:refresh()
        UIManager:setDirty(self, "ui")
    end

    function App:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local sub = bb -- all drawing is in absolute screen coordinates (widget is at 0,0)
        rect(sub, x, y, SW, SH, WHITE)
        if mode == "ruler" then
            paintMetric(sub)
            paintInches(sub)
            centreInfo(sub, 330)
        elseif mode == "proto" then
            paintProtractor(sub)
        else
            paintCalib(sub)
        end
        for i, b in ipairs(self) do
            local p = self.btn_pos[i]
            b:paintTo(bb, x + p[1], y + p[2])
        end
    end

    function App:exit()
        pcall(saveScale)
        UIManager:close(self)
        if on_close then on_close() end
    end

    self_w = App:new{}
    UIManager:show(self_w)
end

return WidgetContainer:extend{ name = "kt_ruler", is_doc_only = false }
