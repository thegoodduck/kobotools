-- Aspect Ratio: Resize width/height keeping the aspect ratio; common ratios explained
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.aspect = function(on_close)
    local K = require("ktkit")
    local function gcd(a, b) a, b = math.floor(a), math.floor(b) while b ~= 0 do a, b = b, a % b end return a end
    K.calcApp{ app = "aspect", title = "Aspect Ratio", on_close = on_close,
        inputs = { { key = "w", label = "Original width", default = 1920, num = true }, { key = "h", label = "Original height", default = 1080, num = true },
            { key = "nw", label = "New width (0 = from height)", default = 1280, num = true }, { key = "nh", label = "New height (0 = from width)", default = 0, num = true } },
        compute = function(v)
            local g = gcd(v.w, v.h)
            local nw, nh = v.nw or 0, v.nh or 0
            if nw > 0 then nh = nw * v.h / v.w elseif nh > 0 then nw = nh * v.w / v.h end
            return { { "Ratio", string.format("%d:%d", v.w / math.max(1, g), v.h / math.max(1, g)) }, { "Decimal", K.fmt(v.w / v.h, 4) }, { "New size", string.format("%d × %d", math.floor(nw + 0.5), math.floor(nh + 0.5)) },
                { "Common", "16:9 video · 4:3 old TV/iPad · 3:2 photos · 21:9 cinema · 1:1 square · 3:4 this Kobo (portrait ≈ 0.74)" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_aspect", is_doc_only = false }
