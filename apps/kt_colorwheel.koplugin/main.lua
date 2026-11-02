-- Colour Wheel: Interactive colour wheel: complementary, triadic, warm/cool and tints explained
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.colorwheel = function(on_close)
    local K = require("ktkit")
    local G
    local sel = 0
    local MODES = { "Complementary", "Triadic", "Analogous", "Split complementary", "Tetradic" }
    local mode = 1
    local function hsl(h, s, l)
        local function f(n) local k = (n + h / 30) % 12; local a = s * math.min(l, 1 - l); return math.floor(255 * (l - a * math.max(-1, math.min(k - 3, 9 - k, 1))) + 0.5) end
        return K.rgb(f(0), f(8), f(4))
    end
    local function partners()
        if mode == 1 then return { sel, sel + 180 } elseif mode == 2 then return { sel, sel + 120, sel + 240 } elseif mode == 3 then return { sel - 30, sel, sel + 30 }
        elseif mode == 4 then return { sel, sel + 150, sel + 210 } else return { sel, sel + 90, sel + 180, sel + 270 } end
    end
    local function paint(bb, x, y, w, h)
        local R = math.floor(math.min(w, h * 0.7) / 2) - 10
        local cx, cy = x + w / 2, y + R + 10
        for seg = 0, 23 do
            local a0, a1 = math.rad(seg * 15 - 90), math.rad((seg + 1) * 15 - 90)
            for ring = 0, 2 do
                local r1, r2 = R * (0.35 + ring * 0.22), R * (0.57 + ring * 0.22)
                local light = ({ 0.75, 0.55, 0.38 })[ring + 1]
                K.poly(bb, { cx + r1 * math.cos(a0), cy + r1 * math.sin(a0), cx + r2 * math.cos(a0), cy + r2 * math.sin(a0), cx + r2 * math.cos(a1), cy + r2 * math.sin(a1), cx + r1 * math.cos(a1), cy + r1 * math.sin(a1) }, hsl(seg * 15, 0.85, light))
            end
        end
        for _, a in ipairs(partners()) do
            local rad = math.rad((a % 360) + 7.5 - 90)
            K.ring(bb, cx + R * 0.68 * math.cos(rad), cy + R * 0.68 * math.sin(rad), 34, K.BLACK, 6)
            K.line(bb, cx, cy, cx + R * 0.6 * math.cos(rad), cy + R * 0.6 * math.sin(rad), 4, K.BLACK)
        end
        local py = y + 2 * R + 40
        local ps = partners()
        local sw = math.floor(w / #ps)
        for i, a in ipairs(ps) do K.rbox(bb, x + (i - 1) * sw + 8, py, sw - 16, 120, hsl(a % 360, 0.85, 0.55), K.BLACK, 3, 16) end
        K.drawText(bb, MODES[mode], 36, x, py + 130, w, 50, K.BLACK, true)
    end
    G = K.game{ title = "Colour Wheel", color = K.C.purple, paint = paint, on_close = on_close,
        tap = function(tx, ty)
            local R = math.floor(math.min(G.bw, G.bh * 0.7) / 2) - 10
            local a = math.deg(math.atan2(ty - (R + 10), tx - G.bw / 2)) + 90
            sel = math.floor((a % 360) / 15) * 15
            G.redraw()
        end,
        rows = { { { text = "Harmony", callback = function() mode = mode % #MODES + 1; G.redraw() end },
            { text = "Theory", callback = function() K.viewer("Colour theory", "Complementary: opposite colours, maximum contrast.\nTriadic: three evenly spaced — vibrant but balanced.\nAnalogous: neighbours — calm and harmonious.\nSplit complementary: a colour plus the two beside its opposite.\nTetradic: two complementary pairs — rich, needs one dominant colour.\n\nWarm colours (red–yellow) advance; cool colours (green–violet) recede. Tints add white, shades add black, tones add grey.") end } } } }
    G.set("Tap the wheel to pick a base colour"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_colorwheel", is_doc_only = false }
