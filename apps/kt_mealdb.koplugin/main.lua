-- Recipes: Thousands of recipes by name, ingredient, cuisine or at random (TheMealDB)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mealdb = function(on_close)
    local K = require("ktkit")
    local API = "https://www.themealdb.com/api/json/v1/1/"
    local function showMeal(id)
        K.work("Loading recipe…", function() return K.getJSON(API .. "lookup.php?i=" .. id) end, function(d)
            local mm = d and d.meals and d.meals[1]
            if not mm then K.info("Not found") return end
            local ing = {}
            for i = 1, 20 do
                local a, b = mm["strIngredient" .. i], mm["strMeasure" .. i]
                if a and a ~= "" then ing[#ing + 1] = "• " .. (b or "") .. " " .. a end
            end
            K.viewer(mm.strMeal, string.format("%s · %s\n\nINGREDIENTS\n%s\n\nMETHOD\n%s", mm.strArea or "", mm.strCategory or "", table.concat(ing, "\n"), mm.strInstructions or ""), { font_size = 26 })
        end)
    end
    local function list(url, title)
        K.work("Loading…", function() return K.getJSON(url) end, function(d)
            if not d or not d.meals then K.info("Nothing found") return end
            local its = {}
            for _, mm in ipairs(d.meals) do its[#its + 1] = { text = mm.strMeal, callback = function() showMeal(mm.idMeal) end } end
            K.menu{ title = title, items = its }
        end)
    end
    local function pickFrom(listUrl, key, filter, title)
        K.work("Loading…", function() return K.getJSON(API .. listUrl) end, function(d)
            if not d or not d.meals then return end
            local its = {}
            for _, x in ipairs(d.meals) do its[#its + 1] = { text = x[key], callback = function() list(API .. "filter.php?" .. filter .. "=" .. K.urlencode(x[key]), x[key]) end } end
            K.menu{ title = title, items = its }
        end)
    end
    K.menu{ title = "Recipes", on_close = on_close, items = {
        { text = "Random recipe", callback = function() K.work("…", function() return K.getJSON(API .. "random.php") end, function(d) if d and d.meals then showMeal(d.meals[1].idMeal) end end) end },
        { text = "Search by name…", callback = function() K.input("Dish", "e.g. curry", function(t) list(API .. "search.php?s=" .. K.urlencode(t), "Search: " .. t) end) end },
        { text = "By main ingredient…", callback = function() K.input("Ingredient", "e.g. chicken_breast", function(t) list(API .. "filter.php?i=" .. K.urlencode(t:gsub(" ", "_")), "With " .. t) end) end },
        { text = "By cuisine", callback = function() pickFrom("list.php?a=list", "strArea", "a", "Cuisines") end },
        { text = "By category", callback = function() pickFrom("list.php?c=list", "strCategory", "c", "Categories") end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mealdb", is_doc_only = false }
