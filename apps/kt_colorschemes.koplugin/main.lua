-- Colour Schemes: Generate harmonious palettes from any colour — analogic, complementary, triad, monochrome — with names
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.colorschemes = function(on_close)
    local K = require("ktkit")
    local st = K.settings("colorschemes")
    local s = st:readSetting("s") or { hex = "D97757", mode = 1 }
    local MODES = { "analogic", "complement", "triad", "quad", "monochrome", "analogic-complement" }
    local cols, G
    local function save() st:saveSetting("s", s); st:flush() end
    local function load()
        K.work("Mixing colours…", function() return K.getJSON("https://www.thecolorapi.com/scheme?count=6&hex=" .. s.hex .. "&mode=" .. MODES[s.mode]) end, function(d)
            if not d or not d.colors then K.info("Could not reach The Color API.") return end
            cols = {}
            for _, c in ipairs(d.colors) do cols[#cols + 1] = { r = c.rgb.r, g = c.rgb.g, b = c.rgb.b, hex = c.hex.value, name = c.name and c.name.value or "" } end
            G.set(MODES[s.mode] .. " scheme from #" .. s.hex); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not cols then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local sh = math.floor((h - 20) / #cols)
        for i, c in ipairs(cols) do
            local col = K.rgb(c.r, c.g, c.b)
            local yy = y + 10 + (i - 1) * sh
            K.rrect(bb, x + 20, yy, w - 40, sh - 12, col, 18)
            local fg = K.lum(col) > 150 and K.BLACK or K.WHITE
            K.drawTextL(bb, c.name, 34, x + 50, yy + sh / 2 - 34, fg, true)
            K.drawTextL(bb, c.hex .. "   rgb(" .. c.r .. ", " .. c.g .. ", " .. c.b .. ")", 22, x + 50, yy + sh / 2 + 8, fg)
        end
    end
    G = K.game{ title = "Colour Schemes", color = K.C.pink, paint = paint, on_close = on_close, rows = {
        { { text = "Base colour…", callback = function() K.input("Base colour (hex, e.g. 0047AB)", "", function(t) t = t:gsub("#", ""):upper(); if t:match("^%x%x%x%x%x%x$") then s.hex = t; save(); load() end end, s.hex) end },
          { text = "Scheme ▶", callback = function() s.mode = s.mode % #MODES + 1; save(); load() end },
          { text = "Random", callback = function() K.seed(); s.hex = string.format("%02X%02X%02X", math.random(0, 255), math.random(0, 255), math.random(0, 255)); save(); load() end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_colorschemes", is_doc_only = false }
