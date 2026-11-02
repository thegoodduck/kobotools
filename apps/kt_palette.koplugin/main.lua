-- Palette Generator: Harmonious colour palettes: lock favourites, get hex codes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.palette = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("palette")
    local saved = st:readSetting("saved") or {}
    local cols, locked = {}, {}
    local MODES = { "Analogous", "Complementary", "Triadic", "Monochrome", "Random pastel", "Earthy" }
    local mode = 1
    local G
    local function hsl(h, s, l)
        local function f(n) local k = (n + h / 30) % 12; local a = s * math.min(l, 1 - l); return math.floor(255 * (l - a * math.max(-1, math.min(k - 3, 9 - k, 1))) + 0.5) end
        return { f(0), f(8), f(4) }
    end
    local function gen()
        local h = math.random(0, 359)
        for i = 1, 5 do
            if not locked[i] then
                local c
                if mode == 1 then c = hsl((h + (i - 3) * 22) % 360, 0.65, 0.35 + i * 0.08)
                elseif mode == 2 then c = hsl((h + (i > 3 and 180 or 0)) % 360, 0.7, 0.3 + (i % 3) * 0.18)
                elseif mode == 3 then c = hsl((h + (i - 1) % 3 * 120) % 360, 0.65, 0.4 + (i > 3 and 0.2 or 0))
                elseif mode == 4 then c = hsl(h, 0.6, 0.15 + i * 0.15)
                elseif mode == 5 then c = hsl(math.random(0, 359), 0.7, 0.8)
                else c = hsl((20 + math.random(0, 60)) % 360, 0.35 + math.random() * 0.2, 0.25 + i * 0.1) end
                cols[i] = c
            end
        end
    end
    local function hex(c) return string.format("#%02X%02X%02X", c[1], c[2], c[3]) end
    local function paint(bb, x, y, w, h)
        local cw = math.floor(w / 5)
        for i, c in ipairs(cols) do
            K.fill(bb, x + (i - 1) * cw, y, cw, h - 120, K.rgb(c[1], c[2], c[3]))
            K.drawText(bb, hex(c), 26, x + (i - 1) * cw, y + h - 115, cw, 50, K.BLACK, true)
            K.drawText(bb, locked[i] and "locked" or "tap to lock", 22, x + (i - 1) * cw, y + h - 65, cw, 40, locked[i] and K.C.red or K.DARK, locked[i])
        end
    end
    G = K.game{ title = "Palette Generator", color = K.C.pink, paint = paint, on_close = on_close,
        tap = function(tx) local i = math.floor(tx / (G.bw / 5)) + 1; locked[i] = not locked[i] or nil; G.redraw() end,
        rows = { { { text = "Generate", bg = K.C.lpink, callback = function() gen(); G.redraw() end }, { text = "Mode", callback = function() mode = mode % #MODES + 1; gen(); G.set(MODES[mode]); G.redraw() end },
            { text = "Save", callback = function() local t = {} for i, c in ipairs(cols) do t[i] = hex(c) end saved[#saved + 1] = table.concat(t, " "); st:saveSetting("saved", saved); st:flush(); K.info("Saved palette", 2) end },
            { text = "Saved", callback = function() K.viewer("Saved palettes", #saved > 0 and table.concat(saved, "\n") or "None yet", { mono = true, font_size = 26 }) end } } } }
    gen(); G.set(MODES[mode] .. " — tap a colour to lock it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_palette", is_doc_only = false }
