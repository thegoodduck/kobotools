-- Coffee Ratios: Brew ratios for pour-over, French press, AeroPress, espresso and cold brew: coffee and water amounts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.coffee = function(on_close)
    local K = require("ktkit")
    local METHODS = { { "Pour-over (V60)", 16, "medium-fine", "3–4 min", 94 }, { "French press", 15, "coarse", "4 min steep", 95 }, { "AeroPress", 13, "fine-medium", "2 min", 85 },
        { "Chemex", 17, "medium-coarse", "4–5 min", 94 }, { "Moka pot", 9, "fine", "until it gurgles", 100 }, { "Espresso", 2, "very fine", "25–30 s", 93 }, { "Cold brew (concentrate)", 5, "very coarse", "12–18 h in the fridge", 20 } }
    local names = {}
    for i, m in ipairs(METHODS) do names[i] = m[1] end
    K.calcApp{ app = "coffee", title = "Coffee Ratios", on_close = on_close, inputs = {
        { key = "m", label = "Method", default = METHODS[1][1], choices = names },
        { key = "cups", label = "Cups (250 ml) or shots", default = 2, num = true },
        { key = "strength", label = "Strength", default = "Normal", choices = { "Mild", "Normal", "Strong" } },
    }, compute = function(v)
        local m = METHODS[1]
        for _, x in ipairs(METHODS) do if x[1] == v.m then m = x end end
        local ratio = m[2] * ({ Mild = 1.12, Normal = 1, Strong = 0.88 })[v.strength]
        local water = m[1] == "Espresso" and (36 * v.cups) or (250 * v.cups)
        local coffee = water / ratio
        return {
            { "Coffee", K.fmt(coffee, 1) .. " g (≈ " .. K.fmt(coffee / 7, 1) .. " tablespoons)" },
            { m[1] == "Espresso" and "Yield (liquid)" or "Water", K.fmt(water, 0) .. " g / ml" },
            { "Ratio", "1 : " .. K.fmt(ratio, 1) },
            { "Grind", m[3] }, { "Brew time", m[4] }, { "Water temperature", m[5] .. " °C" },
            { "Tip", m[1]:find("Cold") and "Dilute 1:1 with water or milk to serve." or "Bloom with twice the coffee's weight in water for 30 s first." },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_coffee", is_doc_only = false }
