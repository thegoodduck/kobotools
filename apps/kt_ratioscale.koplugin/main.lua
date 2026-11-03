-- Ratio Scaler: Scale any ratio or recipe quantity: a : b = c : ?, aspect sizes, map scales and mixing ratios
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ratioscale = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "ratioscale", title = "Ratio Scaler", on_close = on_close, inputs = {
        { key = "a", label = "a", default = 3, num = true }, { key = "b", label = "b", default = 4, num = true },
        { key = "c", label = "c (scale a to this)", default = 9, num = true },
        { key = "scale", label = "Map scale 1 : N", default = 25000, num = true }, { key = "map", label = "Distance on the map (cm)", default = 4, num = true },
    }, compute = function(v)
        local d = v.c * v.b / v.a
        local function gcd(p, q) p, q = math.abs(math.floor(p)), math.abs(math.floor(q)); while q ~= 0 do p, q = q, p % q end return p end
        local g = (v.a == math.floor(v.a) and v.b == math.floor(v.b)) and gcd(v.a, v.b) or 1
        return {
            { v.a .. " : " .. v.b .. " = " .. v.c .. " : ?", K.fmt(d, 4) },
            { "Simplest form", g > 1 and (v.a / g .. " : " .. v.b / g) or (v.a .. " : " .. v.b) },
            { "As a decimal", K.fmt(v.a / v.b, 4) .. " (" .. K.fmt(v.a / v.b * 100, 2) .. "%)" },
            { "Parts of a whole", K.fmt(v.a / (v.a + v.b) * 100, 1) .. "% and " .. K.fmt(v.b / (v.a + v.b) * 100, 1) .. "%" },
            { "Map: real distance", K.fmt(v.map * v.scale / 100000, 3) .. " km (1 cm = " .. K.fmt(v.scale / 100, 0) .. " m)" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ratioscale", is_doc_only = false }
