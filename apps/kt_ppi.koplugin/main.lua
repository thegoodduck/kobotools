-- Screen PPI: Pixel density, dot pitch and size for any screen; this Kobo is 300 ppi
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ppi = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "ppi", title = "Screen PPI", on_close = on_close,
        inputs = { { key = "w", label = "Width (pixels)", default = 1072, num = true }, { key = "h", label = "Height (pixels)", default = 1448, num = true },
            { key = "d", label = "Diagonal (inches)", default = 6, num = true } },
        compute = function(v)
            local diagPx = math.sqrt(v.w ^ 2 + v.h ^ 2)
            local ppi = diagPx / math.max(0.1, v.d)
            local wi, hi = v.w / ppi, v.h / ppi
            return { { "Pixel density", K.fmt(ppi, 1) .. " ppi" }, { "Dot pitch", K.fmt(25.4 / ppi, 4) .. " mm" }, { "Width", K.fmt(wi, 2) .. " in = " .. K.fmt(wi * 2.54, 1) .. " cm" },
                { "Height", K.fmt(hi, 2) .. " in = " .. K.fmt(hi * 2.54, 1) .. " cm" }, { "Aspect ratio", K.fmt(v.h / v.w, 3) .. " (" .. K.fmt(v.w / v.h, 3) .. ")" },
                { "Megapixels", K.fmt(v.w * v.h / 1e6, 2) }, { "Retina distance", K.fmt(3438 / ppi, 1) .. " in (pixels invisible beyond)" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ppi", is_doc_only = false }
