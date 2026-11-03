-- Recipe Cost: What does a dish really cost? Ingredients by pack price and amount used, per serving
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.recipecost = function(on_close)
    local K = require("ktkit")
    local st = K.settings("recipecost")
    local s = st:readSetting("s") or { name = "Pancakes", serves = 4, items = { { n = "Flour", pack = 2.5, packq = 1000, used = 200 }, { n = "Eggs", pack = 4.0, packq = 12, used = 2 }, { n = "Milk", pack = 1.6, packq = 1000, used = 300 }, { n = "Butter", pack = 4.5, packq = 454, used = 30 } } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function cost(it) return (it.pack / math.max(1e-9, it.packq)) * it.used end
    local function paint(bb, x, y, w, h)
        local total = 0
        for _, it in ipairs(s.items) do total = total + cost(it) end
        K.drawText(bb, s.name, 36, x, y + 6, w, 48, K.C.green, true)
        K.drawText(bb, string.format("Total %s · per serving %s (serves %d)", K.fmt(total, 2), K.fmt(total / math.max(1, s.serves), 2), s.serves), 26, x, y + 56, w, 36, K.BLACK, true)
        local vals = {}
        for _, it in ipairs(s.items) do vals[#vals + 1] = { it.n:sub(1, 9), cost(it) } end
        K.bars(bb, x + 20, y + 110, w - 40, math.floor(h * 0.35), vals, K.SEQ, function(v) return K.fmt(v, 2) end)
        local ty = y + 140 + math.floor(h * 0.35)
        for i, it in ipairs(s.items) do
            local yy = ty + (i - 1) * 40
            if yy > y + h - 40 then break end
            K.drawTextL(bb, it.n, 24, x + 30, yy, K.BLACK, true)
            local d = string.format("%s of %s (pack %s for %s) = %s", K.fmt(it.used, 1), K.fmt(it.packq, 0), K.fmt(it.pack, 2), K.fmt(it.packq, 0), K.fmt(cost(it), 2))
            K.drawTextL(bb, d, 20, x + w - 30 - K.textWidth(d, 20), yy + 2, K.DARK)
        end
    end
    local function edit(i)
        local it = s.items[i] or { n = "", pack = 1, packq = 1000, used = 100 }
        K.form(s.items[i] and "Edit ingredient" or "New ingredient", { { "Ingredient (blank = delete)", it.n }, { "Pack price", it.pack, num = true }, { "Pack size (g, ml or count)", it.packq, num = true }, { "Amount used", it.used, num = true } }, function(v)
            if v[1] == "" then if s.items[i] then table.remove(s.items, i) end else it.n, it.pack, it.packq, it.used = v[1], tonumber(v[2]) or 0, tonumber(v[3]) or 1, tonumber(v[4]) or 0; if not s.items[i] then s.items[#s.items + 1] = it end end
            save(); G.redraw(true)
        end)
    end
    G = K.game{ title = "Recipe Cost", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "＋ Ingredient", callback = function() edit(nil) end },
          { text = "Edit…", callback = function() local o = {} for i, it in ipairs(s.items) do o[i] = it.n end K.choose("Edit which?", o, function(i) edit(i) end) end },
          { text = "Recipe…", callback = function() K.form("Recipe", { { "Name", s.name }, { "Servings", s.serves, num = true } }, function(v) s.name = v[1]; s.serves = math.max(1, tonumber(v[2]) or 1); save(); G.redraw(true) end) end } } } }
    G.set("Prices in your currency; amounts in the same unit as the pack"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_recipecost", is_doc_only = false }
