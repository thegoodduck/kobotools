-- Kitchen Converter: Cups, spoons, grams by ingredient, oven temperatures
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.cooking = function(on_close)
    local K = require("ktkit")
    local dens = { Water = 237, Flour = 125, ["Sugar (white)"] = 200, ["Brown sugar"] = 220, ["Icing sugar"] = 120, Butter = 227,
        Rice = 185, Oats = 90, Honey = 340, Milk = 245, ["Cocoa powder"] = 85, Salt = 288, ["Oil"] = 218 }
    local ing = {}
    for k in pairs(dens) do ing[#ing + 1] = k end
    table.sort(ing)
    local units = { cup = 1, tbsp = 1 / 16, tsp = 1 / 48, ml = 1 / 236.6, ["fl oz"] = 1 / 8, g = "g", oz = "oz" }
    local ulist = { "cup", "tbsp", "tsp", "ml", "fl oz", "g", "oz" }
    K.calcApp{ app = "cooking", title = "Kitchen Converter", on_close = on_close,
        inputs = { { key = "q", label = "Amount", default = 1, num = true }, { key = "u", label = "Unit", default = "cup", choices = ulist },
            { key = "i", label = "Ingredient", default = "Flour", choices = ing }, { key = "t", label = "Oven °C (for conversion)", default = 180, num = true } },
        compute = function(v)
            local gpc = dens[v.i] or 237
            local cups
            if v.u == "g" then cups = v.q / gpc elseif v.u == "oz" then cups = v.q * 28.35 / gpc else cups = v.q * units[v.u] end
            local out = {}
            for _, u in ipairs(ulist) do
                local val
                if u == "g" then val = cups * gpc elseif u == "oz" then val = cups * gpc / 28.35 else val = cups / units[u] end
                out[#out + 1] = { u, K.fmt(val, 2) }
            end
            local c = v.t or 180
            local gas = c < 135 and "½–1" or c < 150 and "2" or c < 165 and "3" or c < 177 and "4" or c < 190 and "5" or c < 200 and "6" or c < 220 and "7" or c < 232 and "8" or "9"
            out[#out + 1] = { "Oven", string.format("%d°C = %d°F = gas %s", c, c * 9 / 5 + 32, gas) }
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_cooking", is_doc_only = false }
