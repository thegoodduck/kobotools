-- Food Facts: Look up packaged food by barcode or name: Nutri-Score, nutrients (Open Food Facts)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.foodfacts = function(on_close)
    local K = require("ktkit")
    local function showProduct(p)
        local n = p.nutriments or {}
        local function g(k) return n[k] and K.fmt(tonumber(n[k]) or 0, 1) or "?" end
        K.viewer(p.product_name or "Product", string.format("Brand: %s\nQuantity: %s\nNutri-Score: %s\nNOVA group: %s\nEco-Score: %s\n\nPer 100 g:\nEnergy %s kcal\nFat %s g (saturated %s g)\nCarbs %s g (sugars %s g)\nFibre %s g\nProtein %s g\nSalt %s g\n\nIngredients:\n%s\n\nAllergens: %s",
            p.brands or "?", p.quantity or "?", (p.nutriscore_grade or "?"):upper(), tostring(p.nova_group or "?"), (p.ecoscore_grade or "?"):upper(),
            g("energy-kcal_100g"), g("fat_100g"), g("saturated-fat_100g"), g("carbohydrates_100g"), g("sugars_100g"), g("fiber_100g"), g("proteins_100g"), g("salt_100g"),
            p.ingredients_text or "?", (p.allergens or ""):gsub("en:", "")), { font_size = 26 })
    end
    local FIELDS = "product_name,brands,quantity,nutriscore_grade,nova_group,ecoscore_grade,nutriments,ingredients_text,allergens,code"
    K.menu{ title = "Food Facts", on_close = on_close, items = {
        { text = "Look up barcode…", callback = function() K.input("Barcode (EAN/UPC)", "digits", function(t)
            K.work("Looking up…", function() return K.getJSON("https://world.openfoodfacts.org/api/v2/product/" .. t:gsub("%D", "") .. ".json?fields=" .. FIELDS) end, function(d)
                if d and d.product then showProduct(d.product) else K.info("Product not found") end end) end, "", true) end },
        { text = "Search by name…", callback = function() K.input("Product name", "e.g. muesli", function(t)
            K.work("Searching…", function()
                local d = K.getJSON("https://world.openfoodfacts.org/cgi/search.pl?search_simple=1&json=1&page_size=30&fields=" .. FIELDS .. "&search_terms=" .. K.urlencode(t))
                if d and d.products then return d end
                -- the classic search is often overloaded (503); the newer search service answers instead
                local s2 = K.getJSON("https://search.openfoodfacts.org/search?page_size=30&fields=" .. FIELDS .. "&q=" .. K.urlencode(t))
                if s2 and type(s2.hits) == "table" then
                    for _, p in ipairs(s2.hits) do
                        if type(p.brands) == "table" then
                            local b = {} for _, x in ipairs(p.brands) do b[#b + 1] = tostring(x):gsub("^%a%a:", "") end
                            p.brands = table.concat(b, ", ")
                        end
                        if type(p.product_name) == "table" then p.product_name = p.product_name[1] end
                        if p.nutriscore_grade == "unknown" or p.nutriscore_grade == "not-applicable" then p.nutriscore_grade = nil end
                    end
                    return { products = s2.hits }
                end
            end, function(d)
                if not d or not d.products or #d.products == 0 then K.info("Nothing found (or Open Food Facts is busy — try again)") return end
                local its = {}
                for _, p in ipairs(d.products) do its[#its + 1] = { text = (p.product_name or "?") .. " — " .. (p.brands or ""), mandatory = "Nutri " .. (p.nutriscore_grade or "?"):upper(), callback = function() showProduct(p) end } end
                K.menu{ title = "Results: " .. t, items = its }
            end) end) end },
        { text = "About Nutri-Score", callback = function() K.viewer("Nutri-Score", "A (dark green) = best nutritional quality … E (red) = worst. Computed from energy, sugars, saturated fat, salt (negative) and fibre, protein, fruit/vegetables (positive) per 100 g.\n\nNOVA groups: 1 unprocessed, 2 culinary ingredients, 3 processed, 4 ultra-processed.") end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_foodfacts", is_doc_only = false }
