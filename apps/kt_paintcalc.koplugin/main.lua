-- Paint & Tiles: How much paint, wallpaper or how many tiles a room needs
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.paintcalc = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "paintcalc", title = "Paint & Tiles", on_close = on_close,
        inputs = { { key = "l", label = "Room length (m)", default = 4, num = true }, { key = "w", label = "Room width (m)", default = 3.5, num = true },
            { key = "h", label = "Wall height (m)", default = 2.5, num = true }, { key = "doors", label = "Doors", default = 1, num = true }, { key = "win", label = "Windows", default = 2, num = true },
            { key = "coats", label = "Coats of paint", default = 2, num = true }, { key = "tile", label = "Floor tile size (cm, square)", default = 30, num = true } },
        compute = function(v)
            local walls = 2 * (v.l + v.w) * v.h - (v.doors or 0) * 1.9 - (v.win or 0) * 1.4
            local floor = v.l * v.w
            local paint = walls * (v.coats or 2) / 10
            local t = (v.tile or 30) / 100
            local tiles = t > 0 and math.ceil(floor / (t * t) * 1.1) or 0
            return { { "Wall area", K.fmt(walls, 1) .. " m²" }, { "Floor area", K.fmt(floor, 1) .. " m²" }, { "Paint (≈10 m²/L)", K.fmt(paint, 1) .. " L" },
                { "Ceiling paint", K.fmt(floor * (v.coats or 2) / 10, 1) .. " L" }, { "Wallpaper rolls (5.3 m²)", math.ceil(walls / 5.3 * 1.15) },
                { "Floor tiles (+10% waste)", tiles }, { "Skirting board", K.fmt(2 * (v.l + v.w) - (v.doors or 0) * 0.9, 1) .. " m" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_paintcalc", is_doc_only = false }
