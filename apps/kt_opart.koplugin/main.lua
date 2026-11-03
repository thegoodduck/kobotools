-- Op Art: Optical-illusion art: moiré rings, bulging checkerboards, wave stripes and spirals in two colours
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.opart = function(on_close)
    local K = require("ktkit")
    local st = K.settings("opart")
    local mode = st:readSetting("mode", 1)
    local pal = st:readSetting("pal", 1)
    local MODES = { "Bulging checkerboard", "Moiré rings", "Wave stripes", "Spiral", "Zig-zag tunnel" }
    local PALS = { { "Black & white", K.BLACK, K.WHITE }, { "Red & cream", K.C.red, K.rgb(0xFF, 0xF4, 0xE0) }, { "Blue & yellow", K.C.navy, K.C.yellow }, { "Purple & mint", K.C.purple, K.rgb(0xC0, 0xF0, 0xD8) }, { "Green & pink", K.C.green, K.C.lpink } }
    local param = st:readSetting("param", 1)
    local G
    local function f(u, v, w, h)
        local cx, cy = w / 2, h / 2
        local dx, dy = u - cx, v - cy
        local r = math.sqrt(dx * dx + dy * dy)
        local n = 9 + param * 3
        if mode == 1 then
            local k = 1 + 0.6 * math.exp(-(r / (w * 0.35)) ^ 2)
            local s = w / n
            return (math.floor((cx + dx / k) / s) + math.floor((cy + dy / k) / s)) % 2 == 0
        elseif mode == 2 then
            local r2 = math.sqrt((dx - w * 0.08) ^ 2 + (dy + h * 0.05) ^ 2)
            return (math.floor(r / (w / (n * 3))) + math.floor(r2 / (w / (n * 3)))) % 2 == 0
        elseif mode == 3 then
            return math.floor((v + math.sin(u / w * math.pi * (2 + param)) * h * 0.04 * (1 + v / h)) / (h / (n * 2))) % 2 == 0
        elseif mode == 4 then
            local a = math.atan2(dy, dx)
            return math.floor((a / (2 * math.pi) * (6 + param * 2)) + r / (w / n)) % 2 == 0
        else
            local m = math.max(math.abs(dx) / w, math.abs(dy) / h)
            local a = math.atan2(dy, dx)
            return math.floor(m * n * 3 + math.abs(math.sin(a * (4 + param))) * 1.5) % 2 == 0
        end
    end
    local function paint(bb, x, y, w, h)
        local P = PALS[pal]
        local B = 3
        for py = 0, h - 1, B do
            local px = 0
            local cur = f(px + B / 2, py + B / 2, w, h)
            local start = 0
            while px < w do
                px = px + B
                local v = px < w and f(px + B / 2, py + B / 2, w, h)
                if px >= w or v ~= cur then
                    K.fill(bb, x + start, y + py, math.min(px, w) - start, math.min(B, h - py), cur and P[2] or P[3])
                    start = px; cur = v
                end
            end
        end
    end
    G = K.game{ title = "Op Art", color = K.BLACK, paint = paint, on_close = on_close, rows = {
        { { text = "Style…", callback = function() K.choose("Style", MODES, function(i) mode = i; st:saveSetting("mode", i); st:flush(); G.set(MODES[i]); G.redraw(true) end) end },
          { text = "Colours…", callback = function() local o = {} for i, p in ipairs(PALS) do o[i] = p[1] end K.choose("Colours", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.redraw(true) end) end },
          { text = "Less", callback = function() param = math.max(0, param - 1); st:saveSetting("param", param); st:flush(); G.redraw(true) end },
          { text = "More", callback = function() param = math.min(8, param + 1); st:saveSetting("param", param); st:flush(); G.redraw(true) end } } } }
    G.set(MODES[mode]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_opart", is_doc_only = false }
