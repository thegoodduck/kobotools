-- Cocktails: Cocktail and mocktail recipes by name, ingredient or at random (TheCocktailDB)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.cocktails = function(on_close)
    local K = require("ktkit")
    local API = "https://www.thecocktaildb.com/api/json/v1/1/"
    local function showDrink(id)
        K.work("Loading…", function() return K.getJSON(API .. "lookup.php?i=" .. id) end, function(d)
            local x = d and d.drinks and d.drinks[1]
            if not x then K.info("Not found") return end
            local ing = {}
            for i = 1, 15 do local a, b = x["strIngredient" .. i], x["strMeasure" .. i]; if a and a ~= "" then ing[#ing + 1] = "• " .. (b or "") .. " " .. a end end
            K.viewer(x.strDrink, string.format("%s · %s · %s\n\nINGREDIENTS\n%s\n\nMETHOD\n%s", x.strCategory or "", x.strAlcoholic or "", x.strGlass or "", table.concat(ing, "\n"), x.strInstructions or ""), { font_size = 28 })
        end)
    end
    local function list(url, title)
        K.work("Loading…", function() return K.getJSON(url) end, function(d)
            if not d or type(d.drinks) ~= "table" then K.info("Nothing found") return end
            local its = {}
            for _, x in ipairs(d.drinks) do its[#its + 1] = { text = x.strDrink, callback = function() showDrink(x.idDrink) end } end
            K.menu{ title = title, items = its }
        end)
    end
    K.menu{ title = "Cocktails", on_close = on_close, items = {
        { text = "Random drink", callback = function() K.work("…", function() return K.getJSON(API .. "random.php") end, function(d) if d and d.drinks then showDrink(d.drinks[1].idDrink) end end) end },
        { text = "Search by name…", callback = function() K.input("Drink", "e.g. margarita", function(t) list(API .. "search.php?s=" .. K.urlencode(t), "Search: " .. t) end) end },
        { text = "By ingredient…", callback = function() K.input("Ingredient", "e.g. gin", function(t) list(API .. "filter.php?i=" .. K.urlencode(t), "With " .. t) end) end },
        { text = "Non-alcoholic", callback = function() list(API .. "filter.php?a=Non_Alcoholic", "Non-alcoholic") end },
        { text = "Classic cocktails", callback = function() list(API .. "filter.php?c=Cocktail", "Cocktails") end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_cocktails", is_doc_only = false }
