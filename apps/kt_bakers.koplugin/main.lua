-- Baker's Percentages: Scale bread recipes: flour weight, hydration, salt, yeast and starter in grams
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bakers = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "bakers", title = "Baker's Percentages", on_close = on_close, inputs = {
        { key = "flour", label = "Flour (g)", default = 500, num = true },
        { key = "hyd", label = "Hydration % (water)", default = 70, num = true },
        { key = "salt", label = "Salt %", default = 2, num = true },
        { key = "yeast", label = "Instant yeast %", default = 1, num = true },
        { key = "starter", label = "Sourdough starter % (100% hydration)", default = 0, num = true },
        { key = "loaves", label = "Number of loaves", default = 1, num = true },
    }, compute = function(v)
        local n = math.max(1, v.loaves)
        local F = v.flour * n
        local st = F * v.starter / 100
        -- starter is half flour, half water
        local water = F * v.hyd / 100 - st / 2
        local flour = F - st / 2
        local salt, yeast = F * v.salt / 100, F * v.yeast / 100
        local total = flour + water + st + salt + yeast
        local style = v.hyd < 60 and "stiff dough (bagels, pretzels)" or (v.hyd < 68 and "classic sandwich loaf" or (v.hyd < 76 and "rustic / country loaf" or "very wet (ciabatta, focaccia)"))
        return {
            { "Flour", K.fmt(flour, 0) .. " g" }, { "Water", K.fmt(water, 0) .. " g" }, { "Salt", K.fmt(salt, 1) .. " g" },
            { "Instant yeast", K.fmt(yeast, 1) .. " g (≈ " .. K.fmt(yeast * 1.25, 1) .. " g active dry, " .. K.fmt(yeast * 3, 1) .. " g fresh)" },
            { "Starter", K.fmt(st, 0) .. " g" }, { "Total dough", K.fmt(total, 0) .. " g (" .. K.fmt(total / n, 0) .. " g per loaf)" },
            { "Dough style", style },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bakers", is_doc_only = false }
