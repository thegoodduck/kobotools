-- kobotools: recipe scaler
-- Ingredient lines like "250 g flour" or "1 1/2 cup milk" are parsed, scaled by servings or
-- a factor, shown with nice fractions, and optionally converted from cups/spoons/oz/lb to
-- metric. Recipes are saved in KT.dataDir("recipe").
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

---------------------------------------------------------------------------- parsing
-- unit table: word -> { kind, sing, plur } (sing/plur only for words that pluralise)
local UNITS = {}
local function unit(kind, sing, plur, words)
    for _, w in ipairs(words) do UNITS[w] = { kind = kind, sing = sing, plur = plur or sing } end
end
unit("cup", "cup", "cups", { "cup", "cups", "c" })
unit("tbsp", "tbsp", nil, { "tbsp", "tbsps", "tbs", "tbl", "tablespoon", "tablespoons" })
unit("tsp", "tsp", nil, { "tsp", "tsps", "teaspoon", "teaspoons" })
unit("oz", "oz", nil, { "oz", "ounce", "ounces" })
unit("lb", "lb", nil, { "lb", "lbs", "pound", "pounds" })
unit("g", "g", nil, { "g", "gr", "gram", "grams" })
unit("kg", "kg", nil, { "kg", "kilo", "kilos", "kilogram", "kilograms" })
unit("mg", "mg", nil, { "mg" })
unit("ml", "ml", nil, { "ml", "milliliter", "milliliters", "millilitre", "millilitres" })
unit("l", "l", nil, { "l", "liter", "liters", "litre", "litres" })
unit("dl", "dl", nil, { "dl" })
unit("cl", "cl", nil, { "cl" })
unit("count", "clove", "cloves", { "clove", "cloves" })
unit("count", "slice", "slices", { "slice", "slices" })
unit("count", "can", "cans", { "can", "cans" })
unit("count", "stick", "sticks", { "stick", "sticks" })
unit("count", "pinch", "pinches", { "pinch", "pinches" })
unit("count", "dash", "dashes", { "dash", "dashes" })
unit("count", "bunch", "bunches", { "bunch", "bunches" })
unit("count", "sprig", "sprigs", { "sprig", "sprigs" })
unit("count", "piece", "pieces", { "piece", "pieces" })
unit("count", "head", "heads", { "head", "heads" })

local UNICODE_FRAC = {
    ["\u{00BD}"] = " 1/2", ["\u{00BC}"] = " 1/4", ["\u{00BE}"] = " 3/4", ["\u{2153}"] = " 1/3",
    ["\u{2154}"] = " 2/3", ["\u{215B}"] = " 1/8", ["\u{215C}"] = " 3/8", ["\u{215D}"] = " 5/8",
    ["\u{215E}"] = " 7/8",
}

-- Parse one number ("1 1/2", "3/4", "1.5", "2") at the start of s -> value, rest | nil
local function parseNum(s)
    local a, b, c, rest = s:match("^(%d+)%s+(%d+)/(%d+)(.*)$")
    if a and tonumber(c) > 0 then return tonumber(a) + tonumber(b) / tonumber(c), rest end
    b, c, rest = s:match("^(%d+)/(%d+)(.*)$")
    if b and tonumber(c) > 0 then return tonumber(b) / tonumber(c), rest end
    local d
    d, rest = s:match("^(%d*[%.,]%d+)(.*)$")
    if d then return tonumber((d:gsub(",", "."))), rest end
    d, rest = s:match("^(%d+)(.*)$")
    if d then return tonumber(d), rest end
    return nil
end

-- line -> { qty, qty2, unit = {kind,sing,plur}, name } or { raw = line }
local function parseLine(line)
    local s = line:gsub("\u{2013}", "-"):gsub("\u{2014}", "-")
    for k, v in pairs(UNICODE_FRAC) do s = s:gsub(k, v) end
    s = s:match("^%s*(.-)%s*$")
    if s == "" then return nil end
    local q, rest = parseNum(s)
    if not q then return { raw = s } end
    local q2
    local r2 = rest:match("^%s*%-%s*(.*)$")
    if r2 then
        local v, rr = parseNum(r2)
        if v then q2, rest = v, rr end
    end
    rest = rest:match("^%s*(.-)%s*$")
    local u
    local word, after = rest:match("^(%a+)%.?(.*)$")
    if word then
        local key = word
        if word == "T" then key = "tbsp" elseif word == "t" then key = "tsp" else key = word:lower() end
        if UNITS[key] and (#word > 1 or key == "tbsp" or key == "tsp" or UNITS[key].kind ~= "count") then
            u = UNITS[key]
            rest = after:match("^%s*(.-)%s*$")
            rest = rest:gsub("^[Oo]f%s+", "")
        end
    end
    return { qty = q, qty2 = q2, unit = u, name = rest }
end

---------------------------------------------------------------------------- formatting
local FRACS = {
    { 0, "" }, { 1 / 8, "\u{215B}" }, { 1 / 4, "\u{00BC}" }, { 1 / 3, "\u{2153}" },
    { 3 / 8, "\u{215C}" }, { 1 / 2, "\u{00BD}" }, { 5 / 8, "\u{215D}" }, { 2 / 3, "\u{2154}" },
    { 3 / 4, "\u{00BE}" }, { 7 / 8, "\u{215E}" }, { 1, "" },
}

local function fmtFrac(v)
    if v < 1 / 16 then return "0" end
    if v >= 10 then return string.format("%d", math.floor(v + 0.5)) end
    local whole = math.floor(v)
    local f = v - whole
    local best, bd = FRACS[1], 9
    for _, c in ipairs(FRACS) do
        local d = math.abs(f - c[1])
        if d < bd then best, bd = c, d end
    end
    if best[1] == 1 then whole = whole + 1; best = FRACS[1] end
    if whole == 0 and best[1] == 0 then return "\u{215B}" end
    if whole == 0 then return best[2] end
    if best[1] == 0 then return tostring(whole) end
    return whole .. " " .. best[2]
end

local function trim0(s)
    s = s:gsub("(%..-)0+$", "%1"):gsub("%.$", "")
    return s
end

local function fmtMetric(v, big)
    if big then return trim0(string.format("%.2f", v)) end
    if v < 10 then
        local h = math.floor(v * 2 + 0.5) / 2
        if h == math.floor(h) then return string.format("%d", h) end
        return string.format("%.1f", h)
    elseif v < 100 then
        return string.format("%d", math.floor(v + 0.5))
    end
    return string.format("%d", math.floor(v / 5 + 0.5) * 5)
end

local METRIC = { g = true, kg = true, mg = true, ml = true, l = true, dl = true, cl = true }
-- imperial/US kinds -> metric kind and factor
local CONVERT = {
    cup = { "ml", 240 }, tbsp = { "ml", 15 }, tsp = { "ml", 5 },
    oz = { "g", 28.35 }, lb = { "g", 453.6 },
}

-- Build display text for a parsed line scaled by factor. Returns qtyText, nameText
local function render(p, factor, metric)
    if p.raw then return nil, p.raw end
    local v, v2 = p.qty * factor, p.qty2 and p.qty2 * factor
    local kind = p.unit and p.unit.kind
    local word = p.unit and (v > 1 and p.unit.plur or p.unit.sing) or nil
    if metric and kind and CONVERT[kind] then
        local c = CONVERT[kind]
        kind, v = c[1], v * c[2]
        if v2 then v2 = v2 * c[2] end
        word = kind
    end
    -- tidy metric magnitudes
    local big = false
    if kind == "g" and v >= 1000 then kind, word, v, v2, big = "kg", "kg", v / 1000, v2 and v2 / 1000, true
    elseif kind == "ml" and v >= 1000 then kind, word, v, v2, big = "l", "l", v / 1000, v2 and v2 / 1000, true
    elseif kind == "kg" then
        if v < 1 then kind, word, v, v2 = "g", "g", v * 1000, v2 and v2 * 1000 else big = true end
    elseif kind == "l" then
        if v < 1 then kind, word, v, v2 = "ml", "ml", v * 1000, v2 and v2 * 1000 else big = true end
    end
    local f
    if METRIC[kind or ""] then
        f = function(x) return fmtMetric(x, big) end
    else
        f = fmtFrac
    end
    local q = f(v)
    if v2 then q = q .. "-" .. f(v2) end
    if word then q = q .. " " .. word end
    return q, p.name
end

---------------------------------------------------------------------------- app
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.recipe = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Device = require("device")
    local Geom = require("ui/geometry")
    local UIManager = require("ui/uimanager")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Menu = require("ui/widget/menu")
    local Screen = Device.screen

    local settings = UI.settings(KT, "recipe")
    local recipes = settings:readSetting("recipes")
    if type(recipes) ~= "table" then
        recipes = { {
            name = "Pancakes", base = 4, target = 4, factor = 1, mode = "servings",
            text = "250 g flour\n1 1/2 cup milk\n2 eggs\n1 tbsp sugar\n2 tsp baking powder\n1/2 tsp salt\n3 tbsp butter, melted\n8 oz strawberries\n1 lb apples\nmaple syrup, to serve",
        } }
    end
    local cur = settings:readSetting("cur") or 1
    local metric = settings:readSetting("metric") == true
    local page = 1
    local app
    local gap = 12

    local function save()
        settings:saveSetting("recipes", recipes)
        settings:saveSetting("cur", cur)
        settings:saveSetting("metric", metric)
        settings:flush()
    end
    local function recipe() return recipes[cur] end
    if cur < 1 or cur > #recipes then cur = 1 end

    local function factorOf(r)
        if r.mode == "factor" then return r.factor end
        return r.target / math.max(1, r.base)
    end
    local function fnum(x)
        return (fmtFrac(x):gsub("^0$", "0"))
    end
    local function fnumDec(x)
        if x >= 1 and math.abs(x - math.floor(x + 0.5)) < 0.001 then return tostring(math.floor(x + 0.5)) end
        return fmtFrac(x)
    end

    ------------------------------------------------------------------ actions
    local function editIngredients()
        local r = recipe()
        if not r then return end
        UI.input{
            title = "Ingredients (one per line)", text = r.text, multiline = true,
            hint = "250 g flour\n1 1/2 cup milk\n2 eggs",
            cb = function(t) r.text = t or ""; page = 1; save(); app:fullRefresh() end,
        }
    end
    local function newRecipe()
        UI.input{
            title = "Recipe name", hint = "e.g. Banana bread", ok = "Create",
            cb = function(t)
                t = (t or ""):match("^%s*(.-)%s*$")
                if t == "" then t = "Recipe " .. (#recipes + 1) end
                recipes[#recipes + 1] = { name = t, base = 4, target = 4, factor = 1, mode = "servings", text = "" }
                cur = #recipes; page = 1; save(); app:rebuild()
                editIngredients()
            end,
        }
    end
    local function recipeMenu()
        local menu
        local items = {}
        for i, r in ipairs(recipes) do
            items[#items + 1] = { text = r.name, mandatory = r.base .. " srv", bold = (i == cur),
                callback = function()
                    UIManager:close(menu); cur = i; page = 1; save(); app:fullRefresh()
                end }
        end
        items[#items + 1] = { text = "+ New recipe", callback = function() UIManager:close(menu); newRecipe() end }
        menu = Menu:new{
            title = "Recipes", item_table = items,
            width = Screen:getWidth(), height = Screen:getHeight(),
            is_borderless = true, is_popout = false, is_enable_shortcut = false, items_per_page = 9,
        }
        menu.onMenuSelect = function(_, item) if item.callback then item.callback() end return true end
        UIManager:show(menu)
    end
    local function recipeSheet()
        local r = recipe()
        if not r then return end
        UI.sheet(r.name, {
            { text = "Rename", cb = function()
                UI.input{ title = "Recipe name", text = r.name, cb = function(t)
                    t = (t or ""):match("^%s*(.-)%s*$")
                    if t ~= "" then r.name = t; save(); app:rebuild() end
                end }
            end },
            { text = "Original servings (now " .. r.base .. ")", cb = function()
                UI.input{ title = "Servings the recipe makes", text = tostring(r.base), number = true, cb = function(t)
                    local n = math.floor(tonumber(t) or 0)
                    if n >= 1 and n <= 99 then
                        r.base = n
                        save(); app:rebuild()
                    else
                        UI.info("Enter a whole number from 1 to 99.")
                    end
                end }
            end },
            { text = "Delete this recipe", cb = function()
                UI.confirm("Delete \"" .. r.name .. "\"?", "Delete", function()
                    table.remove(recipes, cur)
                    if cur > #recipes then cur = #recipes end
                    if cur < 1 then cur = 1 end
                    page = 1; save(); app:fullRefresh()
                end)
            end },
        })
    end

    local function setTarget(n)
        local r = recipe()
        r.target = math.max(1, math.min(99, n))
        page = 1; save(); app:rebuild()
    end
    local function setFactor(x)
        local r = recipe()
        r.factor = math.max(0.25, math.min(20, x))
        page = 1; save(); app:rebuild()
    end

    ------------------------------------------------------------------ UI
    local FIT = 10 -- rows that fit without a pager
    local PER = 8  -- rows per page when a pager is needed
    local ROW_H = 62

    local function buildList(r, inner, factor)
        local lines = {}
        for ln in (r.text or ""):gmatch("[^\r\n]+") do
            local p = parseLine(ln)
            if p then lines[#lines + 1] = p end
        end
        if #lines == 0 then
            return UI.vcol({ UI.vspace(30),
                UI.para("No ingredients yet. Tap Edit and type one per line, for example:\n\n250 g flour\n1 1/2 cup milk\n2 eggs", 34, inner, { fg = UI.GRAY }) }, 0)
        end
        local per = (#lines <= FIT) and FIT or PER
        local pages = math.max(1, math.ceil(#lines / per))
        if page > pages then page = pages end
        local col1 = 460
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#lines, page * per) do
            local q, name = render(lines[i], factor, metric)
            local row
            if q then
                row = UI.hrow({
                    UI.fixed(UI.text(q, 36, { bold = true, max_width = col1 - 16 }), col1, ROW_H),
                    UI.fixed(UI.text(name, 36, { max_width = inner - col1 }), inner - col1, ROW_H),
                }, 0)
            else
                row = UI.fixed(UI.text(name, 34, { fg = UI.GRAY, max_width = inner }), inner, ROW_H)
            end
            rows[#rows + 1] = row
        end
        local out = { UI.vspace(8), UI.vcol(rows, 0) }
        if pages > 1 then
            out[#out + 1] = UI.vspace(8)
            out[#out + 1] = UI.pager(inner, 90, page, pages, function(pg) page = pg; app:rebuild() end)
        end
        return UI.vcol(out, 0)
    end

    local function build(a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local r = recipe()
        if not r then
            return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
                UI.vcol({ UI.vspace(40), UI.text("No recipes saved.", 40, { bold = true }), UI.vspace(30),
                    UI.btn{ text = "New recipe", w = inner, h = 130, size = 40, dark = true, cb = newRecipe } }, 0) }
        end
        local factor = factorOf(r)
        local third = math.floor((inner - 2 * gap) / 3)
        local top = UI.hrow({
            UI.btn{ text = "Recipes", w = third, h = 96, size = 32, cb = recipeMenu },
            UI.btn{ text = "Edit", w = third, h = 96, size = 32, dark = true, cb = editIngredients },
            UI.btn{ text = "More", w = third, h = 96, size = 32, cb = recipeSheet },
        }, gap)
        local modes = UI.hrow({
            UI.btn{ text = "Servings", w = third, h = 96, size = 32, dark = r.mode ~= "factor",
                cb = function() r.mode = "servings"; page = 1; save(); app:rebuild() end },
            UI.btn{ text = "Factor", w = third, h = 96, size = 32, dark = r.mode == "factor",
                cb = function() r.mode = "factor"; page = 1; save(); app:rebuild() end },
            UI.btn{ text = metric and "Metric: ON" or "Metric: off", w = third, h = 96, size = 30, dark = metric,
                cb = function() metric = not metric; save(); app:rebuild() end },
        }, gap)

        local label, minus, plus, presets, preset_cb, preset_label, preset_active
        if r.mode == "factor" then
            label = "Factor \u{00D7}" .. fnumDec(r.factor) .. "  (" .. fnumDec(r.base * r.factor) .. " servings)"
            minus = function() setFactor(r.factor - 0.25) end
            plus = function() setFactor(r.factor + 0.25) end
            presets = { 0.5, 1, 2, 3, 4 }
            preset_cb = setFactor
            preset_label = function(x) return "\u{00D7}" .. fnumDec(x) end
            preset_active = function(x) return r.factor == x end
        else
            label = r.target .. (r.target == 1 and " serving" or " servings") .. "  (\u{00D7}" .. fnumDec(factor) .. ")"
            minus = function() setTarget(r.target - 1) end
            plus = function() setTarget(r.target + 1) end
            presets = { 1, 2, 4, 6, 8 }
            preset_cb = setTarget
            preset_label = function(x) return tostring(x) end
            preset_active = function(x) return r.target == x end
        end
        local sw_ = inner - 2 * 130 - 2 * gap
        local stepper = UI.hrow({
            UI.btn{ text = "\u{2212}", w = 130, h = 110, size = 46, cb = minus },
            UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = sw_, h = 110 },
                UI.text(label, 36, { bold = true, max_width = sw_ }) }, sw_, 110),
            UI.btn{ text = "+", w = 130, h = 110, size = 46, cb = plus },
        }, gap)
        local pw = math.floor((inner - 4 * gap) / 5)
        local prow = {}
        for _, x in ipairs(presets) do
            prow[#prow + 1] = UI.btn{ text = preset_label(x), w = pw, h = 90, size = 32,
                dark = preset_active(x), cb = function() preset_cb(x) end }
        end
        local subtitle = "Recipe makes " .. r.base .. (metric and "  -  metric" or "")

        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({
                UI.vspace(10),
                UI.text(r.name, 46, { bold = true, max_width = inner }),
                UI.text(subtitle, 26, { fg = UI.GRAY, max_width = inner }),
                UI.vspace(8), top, UI.vspace(gap), modes, UI.vspace(gap),
                stepper, UI.vspace(gap), UI.hrow(prow, gap), UI.vspace(10),
                UI.hline(inner),
                buildList(r, inner, factor),
            }, 0) }
    end

    app = UI.app{
        title = "Recipe Scaler",
        on_exit = on_close,
        before_exit = function() save() end,
        build = build,
    }
end

return WidgetContainer:extend{ name = "kt_recipe", is_doc_only = false }
