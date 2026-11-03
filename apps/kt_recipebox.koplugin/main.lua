-- Recipe Box: Save your own recipes with ingredients, steps, servings and tags; search them
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.recipebox = function(on_close)
    local K = require("ktkit")
    local st = K.settings("recipebox")
    local recipes = st:readSetting("recipes") or { { name = "Pancakes", tags = "breakfast", serves = 4, ing = "200 g flour\n2 eggs\n300 ml milk\n1 tbsp sugar\npinch of salt", steps = "Whisk everything to a smooth batter.\nRest 10 minutes.\nFry ladlefuls in a hot buttered pan, flipping once." } }
    local m
    local build
    local function save() st:saveSetting("recipes", recipes); st:flush() end
    local function edit(r)
        K.form(r and "Edit recipe" or "New recipe", { { "Name", r and r.name or "" }, { "Tags", r and r.tags or "" }, { "Serves", r and r.serves or 2, num = true } }, function(v)
            local t = r or {}
            t.name, t.tags, t.serves = v[1] ~= "" and v[1] or "Recipe", v[2], tonumber(v[3]) or 2
            K.input("Ingredients (one per line)", "", function(ing)
                t.ing = ing
                K.input("Steps (one per line)", "", function(steps)
                    t.steps = steps
                    if not r then recipes[#recipes + 1] = t end
                    save(); build()
                end, t.steps or "", false, true)
            end, t.ing or "", false, true)
        end)
    end
    local function show(r)
        local steps, n = {}, 0
        for l in (r.steps or ""):gmatch("[^\n]+") do n = n + 1; steps[#steps + 1] = n .. ". " .. l end
        K.viewer(r.name, string.format("Serves %s   %s\n\nINGREDIENTS\n%s\n\nMETHOD\n%s", r.serves or "?", r.tags ~= "" and ("#" .. r.tags) or "", (r.ing or ""):gsub("([^\n]+)", "• %1"), table.concat(steps, "\n")), { font_size = 27,
            buttons = {{ { text = "Edit", callback = function() edit(r) end } }} })
    end
    build = function(filter)
        table.sort(recipes, function(a, b) return a.name:lower() < b.name:lower() end)
        local items = { { text = "＋ New recipe", callback = function() edit(nil) end }, { text = "Search…", callback = function() K.input("Search name, tag or ingredient", "", function(q) build(q:lower()) end) end } }
        for i, r in ipairs(recipes) do
            local hay = (r.name .. " " .. (r.tags or "") .. " " .. (r.ing or "")):lower()
            if not filter or hay:find(filter, 1, true) then
                items[#items + 1] = { text = r.name, mandatory = r.tags, callback = function() show(r) end,
                    hold_callback = function() K.confirm("Delete " .. r.name .. "?", function() table.remove(recipes, i); save(); build() end) end }
            end
        end
        local title = filter and ("Recipes: " .. filter) or ("Recipe Box (" .. #recipes .. ")")
        if m then K.refill(m, title, items) else m = K.menu{ title = title, items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_recipebox", is_doc_only = false }
