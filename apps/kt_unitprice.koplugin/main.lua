-- kobotools: unit price comparer
-- Add 2-6 items (price, quantity, unit), prices are normalised to a common unit per kind
-- (weight / volume / each), ranked cheapest first with a "% more expensive" column and the
-- best value highlighted. Items are saved between runs.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

local MAX_ITEMS = 6

-- unit -> { kind, factor to base (g / ml / each) }
local UNITS = {
    g = { "mass", 1 }, kg = { "mass", 1000 }, oz = { "mass", 28.349523 }, lb = { "mass", 453.59237 },
    ml = { "vol", 1 }, l = { "vol", 1000 },
    each = { "count", 1 },
}
local UNIT_ORDER = { "g", "kg", "oz", "lb", "ml", "l", "each" }
-- comparison units per kind: { label, factor to base }
local TARGETS = {
    mass = { { "kg", 1000 }, { "100 g", 100 }, { "lb", 453.59237 }, { "oz", 28.349523 } },
    vol = { { "l", 1000 }, { "100 ml", 100 } },
    count = { { "each", 1 } },
}
local KIND_ORDER = { "mass", "vol", "count" }
local KIND_NAME = { mass = "Weight", vol = "Volume", count = "Count" }

local function priceStr(v)
    if v >= 100 then return string.format("%.1f", v) end
    if v >= 1 then return string.format("%.2f", v) end
    return string.format("%.3f", v)
end
local function numStr(v)
    if v == math.floor(v) then return string.format("%d", v) end
    return (string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", ""))
end
local function pctStr(p)
    if p < 10 then return string.format("+%.1f%%", p) end
    return string.format("+%.0f%%", p)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.unitprice = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Geom = require("ui/geometry")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local RightContainer = require("ui/widget/container/rightcontainer")

    local settings = UI.settings(KT, "unitprice")
    local st = settings:readSetting("st")
    if type(st) ~= "table" then st = {} end
    st.items = type(st.items) == "table" and st.items or {}
    st.target = type(st.target) == "table" and st.target or {} -- kind -> index in TARGETS[kind]
    local app
    local gap = 12

    local function save() settings:saveSetting("st", st); settings:flush() end
    local function target(kind)
        local list = TARGETS[kind]
        local i = st.target[kind] or 1
        if i > #list then i = 1 end
        return list[i], i
    end
    local function nextName()
        local used = {}
        for _, it in ipairs(st.items) do used[it.name] = true end
        for i = 1, 26 do
            local n = "Item " .. string.char(64 + i)
            if not used[n] then return n end
        end
        return "Item"
    end

    local function parseNum(t)
        return tonumber(((t or ""):gsub(",", "."):match("^%s*(.-)%s*$")))
    end

    ---------------------------------------------------------------- editing
    local function askNumber(title, cur, cb)
        UI.input{ title = title, text = cur, number = true, ok = "OK", cb = function(t)
            local v = parseNum(t)
            if not v or v <= 0 or v > 1e9 then
                UI.info("Enter a number greater than 0.", 3)
                return
            end
            cb(v)
        end }
    end
    local function pickUnit(cb)
        local items = {}
        for _, u in ipairs(UNIT_ORDER) do
            items[#items + 1] = { text = u == "each" and "each (count)" or u, cb = function() cb(u) end }
        end
        UI.sheet("Unit", items)
    end
    local function commit() save(); app:rebuild() end

    local function addItem()
        if #st.items >= MAX_ITEMS then return end
        local it = { name = nextName() }
        askNumber("Price of " .. it.name, "", function(price)
            it.price = price
            askNumber("Quantity (e.g. 500 for 500 g)", "", function(qty)
                it.qty = qty
                pickUnit(function(u)
                    it.unit = u
                    st.items[#st.items + 1] = it
                    commit()
                end)
            end)
        end)
    end
    local function editItem(idx)
        local it = st.items[idx]
        if not it then return end
        UI.sheet(it.name .. ":  " .. numStr(it.price) .. " for " .. numStr(it.qty) .. " " .. it.unit, {
            { text = "Change price", cb = function()
                askNumber("Price of " .. it.name, numStr(it.price), function(v) it.price = v; commit() end)
            end },
            { text = "Change quantity", cb = function()
                askNumber("Quantity of " .. it.name, numStr(it.qty), function(v) it.qty = v; commit() end)
            end },
            { text = "Change unit", cb = function() pickUnit(function(u) it.unit = u; commit() end) end },
            { text = "Rename", cb = function()
                UI.input{ title = "Name", text = it.name, ok = "OK", cb = function(t)
                    t = (t or ""):match("^%s*(.-)%s*$")
                    if t ~= "" then it.name = t:sub(1, 24); commit() end
                end }
            end },
            { text = "Remove", cb = function() table.remove(st.items, idx); commit() end },
        })
    end

    ---------------------------------------------------------------- results
    -- group by kind, normalise, sort cheapest first
    local function groups()
        local out = {}
        for _, kind in ipairs(KIND_ORDER) do
            local list = {}
            local tgt = target(kind)
            for i, it in ipairs(st.items) do
                local u = UNITS[it.unit]
                if u[1] == kind then
                    local base_qty = it.qty * u[2]
                    list[#list + 1] = { idx = i, it = it, per = it.price / base_qty * tgt[2] }
                end
            end
            if #list > 0 then
                table.sort(list, function(a, b)
                    if a.per ~= b.per then return a.per < b.per end
                    return a.idx < b.idx
                end)
                out[#out + 1] = { kind = kind, list = list, tgt = tgt }
            end
        end
        return out
    end

    local ROW_H = 134
    local function cell(widget, w, h) return LeftContainer:new{ dimen = Geom:new{ w = w, h = h }, widget } end

    local function itemRow(inner, g, rank, e)
        local best = rank == 1 and #g.list >= 2
        local top = g.list[1].per
        local fg = best and UI.WHITE or UI.BLACK
        local sub = best and UI.WHITE or UI.GRAY
        local c1, c3, c4 = 70, 300, 220
        local c2 = inner - c1 - c3 - c4 - 16
        local pct
        if best then pct = "BEST"
        elseif rank == 1 then pct = ""
        elseif top > 0 then pct = pctStr((e.per / top - 1) * 100)
        else pct = "" end
        local row = UI.hrow({
            CenterContainer:new{ dimen = Geom:new{ w = c1, h = ROW_H }, UI.text(tostring(rank), 44, { bold = true, fg = fg }) },
            LeftContainer:new{ dimen = Geom:new{ w = c2, h = ROW_H },
                UI.vcol({
                    UI.text(e.it.name, 30, { bold = true, fg = fg, max_width = c2 - 10 }),
                    UI.text(numStr(e.it.price) .. " for " .. numStr(e.it.qty) .. " " .. e.it.unit, 22, { fg = sub, max_width = c2 - 10 }),
                }, 0) },
            RightContainer:new{ dimen = Geom:new{ w = c3, h = ROW_H },
                UI.text(priceStr(e.per) .. " /" .. g.tgt[1], 34, { bold = true, fg = fg, max_width = c3 - 10 }) },
            RightContainer:new{ dimen = Geom:new{ w = c4, h = ROW_H }, UI.text(pct, 36, { bold = true, fg = fg, max_width = c4 - 14 }) },
        }, 0)
        return UI.btn{ widget = row, w = inner, h = ROW_H, border = best and 3 or 0, radius = 0,
            dark = best, cb = function() editItem(e.idx) end }
    end

    local function build(a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local col = { UI.vspace(10) }
        local half = math.floor((inner - gap) / 2)
        col[#col + 1] = UI.hrow({
            UI.btn{ text = "Add item (" .. #st.items .. "/" .. MAX_ITEMS .. ")", w = half, h = 100, size = 34, dark = true,
                enabled = #st.items < MAX_ITEMS, cb = addItem },
            UI.btn{ text = "Clear all", w = half, h = 100, size = 34, enabled = #st.items > 0, cb = function()
                UI.confirm("Remove all items?", "Clear", function() st.items = {}; commit() end)
            end },
        }, gap)
        col[#col + 1] = UI.vspace(14)
        local gs = groups()
        if #st.items == 0 then
            col[#col + 1] = UI.vspace(30)
            col[#col + 1] = UI.para("Tap \"Add item\" for each product: price, quantity and unit (g, kg, oz, lb, ml, l or each). "
                .. "Add at least two to see the cheapest.", 32, inner, { align = "center", fg = UI.GRAY })
        elseif #st.items == 1 then
            col[#col + 1] = UI.para("Add at least one more item to compare.", 30, inner, { align = "center", fg = UI.GRAY })
            col[#col + 1] = UI.vspace(10)
        end
        for _, g in ipairs(gs) do
            -- heading with the comparison unit toggle
            local _, ti = target(g.kind)
            local head = KIND_NAME[g.kind] .. "  -  price per " .. g.tgt[1]
            local tw = 300
            local hh = 84
            local hw = inner - tw - gap
            local hr = { LeftContainer:new{ dimen = Geom:new{ w = hw, h = hh }, UI.text(head, 32, { bold = true, max_width = hw - 10 }) } }
            if #TARGETS[g.kind] > 1 then
                hr[#hr + 1] = UI.hspace(gap)
                hr[#hr + 1] = UI.btn{ text = "Unit: " .. g.tgt[1], w = tw, h = 70, size = 28, cb = function()
                    st.target[g.kind] = ti % #TARGETS[g.kind] + 1
                    commit()
                end }
            end
            col[#col + 1] = UI.hrow(hr, 0)
            col[#col + 1] = UI.hline(inner, UI.BLACK)
            for rank, e in ipairs(g.list) do
                col[#col + 1] = itemRow(inner, g, rank, e)
                col[#col + 1] = UI.hline(inner, UI.LGRAY)
            end
            col[#col + 1] = UI.vspace(14)
        end
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m, UI.vcol(col, 0) }
    end

    app = UI.app{
        title = "Unit Price",
        on_exit = on_close,
        before_exit = function() save() end,
        build = build,
    }
end

return WidgetContainer:extend{ name = "kt_unitprice", is_doc_only = false }
