-- kobotools: reusable checklists
-- Packing / groceries / travel / camping templates, create / rename / duplicate / delete lists,
-- tap an item to check it, "Reset checks" to untick everything, progress shown as n/m.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

local TEMPLATES = {
    { name = "Packing", items = {
        "Passport / ID", "Wallet and cards", "Phone and charger", "Headphones", "Toothbrush and toothpaste",
        "Deodorant", "Medication", "Underwear", "Socks", "T-shirts", "Trousers", "Jacket", "Sleepwear",
        "Glasses / contacts", "Sunscreen" } },
    { name = "Groceries", items = {
        "Milk", "Eggs", "Bread", "Butter", "Cheese", "Fruit", "Vegetables", "Rice or pasta",
        "Coffee or tea", "Meat or fish", "Cleaning supplies", "Toilet paper" } },
    { name = "Travel", items = {
        "Book tickets", "Check passport validity", "Travel insurance", "Currency / cards",
        "Download maps and tickets", "Tell the bank", "Online check-in", "Take out the trash",
        "Unplug appliances", "Lock windows and doors" } },
    { name = "Camping", items = {
        "Tent and pegs", "Sleeping bag", "Sleeping mat", "Stove and fuel", "Lighter / matches",
        "Cooking pot and utensils", "Water bottles", "Torch / headlamp", "First-aid kit", "Insect repellent",
        "Warm layer", "Rain jacket", "Trash bags" } },
}

local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function fromTemplate(tpl)
    local l = { name = tpl.name, items = {} }
    for _, text in ipairs(tpl.items) do table.insert(l.items, { text = text, done = false }) end
    return l
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Blitbuffer = require("ffi/blitbuffer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local floor = math.floor

    local settings = UI.settings(KT, "checklists")
    local lists = settings:readSetting("lists")
    if type(lists) ~= "table" then
        lists = {}
        for i = 1, 3 do table.insert(lists, fromTemplate(TEMPLATES[i])) end
    end
    -- repair a damaged file without losing the lists in it: every list needs a name and items with text
    for i = #lists, 1, -1 do
        local l = lists[i]
        if type(l) ~= "table" then table.remove(lists, i)
        else
            if type(l.name) ~= "string" then l.name = "List " .. i end
            if type(l.items) ~= "table" then l.items = {} end
            for k = #l.items, 1, -1 do
                local it = l.items[k]
                if type(it) ~= "table" then table.remove(l.items, k)
                elseif type(it.text) ~= "string" then it.text = type(it.text) == "number" and tostring(it.text) or "" end
            end
        end
    end
    local current = settings:readSetting("current") or 1
    if not lists[current] then current = 1 end

    local view = "items" -- or "lists"
    local page = 1
    local app
    if #lists == 0 then view = "lists" end

    local function save()
        settings:saveSetting("lists", lists)
        settings:saveSetting("current", current)
        settings:flush()
    end

    local function counts(list)
        local d = 0
        for _, it in ipairs(list.items) do if it.done then d = d + 1 end end
        return d, #list.items
    end

    local function resetChecks(list)
        for _, it in ipairs(list.items) do it.done = false end
    end

    local function addItem()
        UI.input{ title = "New item", hint = "Item name", ok = "Add", cb = function(t)
            t = trim(t)
            if t == "" then return end
            table.insert(lists[current].items, { text = t, done = false })
            page = math.huge -- jump to last page (clamped when built)
            save(); app:rebuild()
        end }
    end

    local function itemSheet(list, idx)
        local item = list.items[idx]
        UI.sheet(item.text, {
            { text = item.done and "Uncheck" or "Check", cb = function()
                item.done = not item.done; save(); app:rebuild() end },
            { text = "Edit", cb = function()
                UI.input{ title = "Edit item", text = item.text, cb = function(t)
                    t = trim(t)
                    if t == "" then return end
                    item.text = t; save(); app:rebuild()
                end }
            end },
            { text = "Move up", cb = function()
                if idx > 1 then
                    list.items[idx], list.items[idx - 1] = list.items[idx - 1], list.items[idx]
                    save(); app:rebuild()
                end
            end },
            { text = "Move down", cb = function()
                if idx < #list.items then
                    list.items[idx], list.items[idx + 1] = list.items[idx + 1], list.items[idx]
                    save(); app:rebuild()
                end
            end },
            { text = "Delete", cb = function()
                table.remove(list.items, idx); save(); app:rebuild() end },
        })
    end

    local function addList(l)
        table.insert(lists, l)
        current = #lists; page = 1; view = "items"
        save(); app:rebuild()
    end

    local function newList()
        local rows = {
            { text = "Blank list", cb = function()
                UI.input{ title = "New list", hint = "List name", ok = "Create", cb = function(t)
                    t = trim(t)
                    if t == "" then return end
                    addList({ name = t, items = {} })
                end }
            end },
        }
        for _, tpl in ipairs(TEMPLATES) do
            table.insert(rows, { text = "Template: " .. tpl.name, cb = function() addList(fromTemplate(tpl)) end })
        end
        UI.sheet("New list", rows)
    end

    local function listSheet(idx)
        local l = lists[idx]
        UI.sheet(l.name, {
            { text = "Rename", cb = function()
                UI.input{ title = "Rename list", text = l.name, cb = function(t)
                    t = trim(t)
                    if t == "" then return end
                    l.name = t; save(); app:rebuild()
                end }
            end },
            { text = "Reset all checks", cb = function() resetChecks(l); save(); app:rebuild() end },
            { text = "Duplicate", cb = function()
                local c = { name = l.name .. " copy", items = {} }
                for _, it in ipairs(l.items) do table.insert(c.items, { text = it.text, done = false }) end
                table.insert(lists, idx + 1, c)
                if current > idx then current = current + 1 end
                save(); app:rebuild()
            end },
            { text = "Delete list", cb = function()
                UI.confirm("Delete list \"" .. l.name .. "\" and all its items?", "Delete", function()
                    table.remove(lists, idx)
                    if current > #lists then current = math.max(1, #lists) end
                    if #lists == 0 then view = "lists" end
                    save(); app:rebuild()
                end)
            end },
        })
    end

    local function resetAll()
        local l = lists[current]
        local d = counts(l)
        if d == 0 then UI.info("Nothing is checked.", 2) return end
        UI.confirm("Uncheck all " .. d .. " checked item" .. (d == 1 and "" or "s") .. "?", "Reset", function()
            resetChecks(l); save(); app:rebuild()
        end)
    end

    local function progressBar(w, d, n)
        local LineWidget = require("ui/widget/linewidget")
        local Geom = require("ui/geometry")
        local h = 16
        local fill = n > 0 and floor(w * d / n) or 0
        local parts = {}
        if fill > 0 then
            table.insert(parts, LineWidget:new{ dimen = Geom:new{ w = fill, h = h }, background = UI.BLACK })
        end
        if w - fill > 0 then
            table.insert(parts, LineWidget:new{ dimen = Geom:new{ w = w - fill, h = h }, background = UI.LGRAY })
        end
        return UI.hrow(parts, 0)
    end

    local function buildItems(bw, bh)
        local m = UI.margin
        local list = lists[current]
        local d, n = counts(list)
        local inner = bw - 2 * m
        local toolbar_h, foot_h, row_h = 100, 100, 112
        local avail = bh - toolbar_h - foot_h - 110 - 5 * 14 - 30
        local per = math.max(1, floor(avail / row_h))
        local pages = math.max(1, math.ceil(n / per))
        if page > pages then page = pages end
        if page < 1 then page = 1 end

        local rows = {}
        for i = (page - 1) * per + 1, math.min(n, page * per) do
            local it = list.items[i]
            local toggle = function() it.done = not it.done; save(); app:rebuild() end
            local box = UI.btn{ text = it.done and "\u{2713}" or "", w = 76, h = 76, size = 44, border = 4,
                radius = 8, cb = toggle }
            local label = UI.text(it.text, 32, { max_width = inner - 76 - 130 - 40,
                fg = it.done and Blitbuffer.COLOR_GRAY_7 or UI.BLACK })
            local text_btn = UI.tappable(label, inner - 76 - 130 - 30, row_h - 6, toggle,
                function() itemSheet(list, i) end)
            local more = UI.btn{ text = "...", w = 110, h = 76, size = 30, cb = function() itemSheet(list, i) end }
            table.insert(rows, UI.vcol({
                UI.hrow({ box, UI.hspace(14), text_btn, more }, 0),
                UI.vspace(4),
                UI.hline(inner),
            }, 0))
        end
        if n == 0 then
            table.insert(rows, UI.vspace(60))
            table.insert(rows, UI.text("No items yet. Tap \"+ Add\".", 32, { fg = UI.GRAY }))
        end

        local w1, w2 = floor(inner * 0.24), floor(inner * 0.30)
        local toolbar = UI.hrow({
            UI.btn{ text = "Lists", w = w1, h = toolbar_h, size = 30,
                cb = function() view = "lists"; page = 1; app:rebuild() end },
            UI.btn{ text = "+ Add", w = w2, h = toolbar_h, size = 34, dark = true, cb = addItem },
            UI.btn{ text = "Reset checks", w = inner - w1 - w2 - 24, h = toolbar_h, size = 26,
                enabled = d > 0, cb = resetAll },
        }, 12)

        local head = UI.hrow({
            UI.fixed(UI.text(list.name, 34, { bold = true, max_width = inner - 200 }), inner - 190, 60),
            UI.text(d .. "/" .. n, 34, { bold = true }),
        }, 0)

        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 14)
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), toolbar, UI.vspace(14), head, UI.vspace(4), progressBar(inner, d, n),
                UI.vspace(10), area, UI.vspace(14), foot }, 0) }
    end

    local function buildLists(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local row_h, foot_h = 150, 100
        local per = math.max(1, floor((bh - 100 - foot_h - 80) / row_h))
        local pages = math.max(1, math.ceil(#lists / per))
        if page > pages then page = pages end
        if page < 1 then page = 1 end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#lists, page * per) do
            local l = lists[i]
            local d, n = counts(l)
            local mark = (i == current) and "\u{2022} " or ""
            local label = UI.vcol({
                UI.text(mark .. l.name, 34, { bold = i == current, max_width = inner - 280 }),
                UI.text(d .. "/" .. n .. " checked", 24, { fg = UI.GRAY }),
            }, 4)
            table.insert(rows, UI.vcol({
                UI.hrow({
                    UI.tappable(label, inner - 140, row_h - 8, function()
                        current = i; view = "items"; page = 1; save(); app:rebuild() end,
                        function() listSheet(i) end),
                    UI.btn{ text = "...", w = 110, h = 76, size = 30, cb = function() listSheet(i) end },
                }, 0),
                UI.hline(inner),
            }, 0))
        end
        if #lists == 0 then
            table.insert(rows, UI.vspace(40))
            table.insert(rows, UI.text("No lists. Tap \"+ New list\".", 32, { fg = UI.GRAY }))
        end
        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 10)
        local top = UI.hrow({
            UI.btn{ text = "< Back", w = floor(inner * 0.4), h = 90, size = 28, enabled = #lists > 0,
                cb = function() view = "items"; page = 1; app:rebuild() end },
            UI.btn{ text = "+ New list", w = inner - floor(inner * 0.4) - 12, h = 90, size = 30, dark = true,
                cb = newList },
        }, 12)
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), top, UI.vspace(14), area, UI.vspace(14), foot }, 0) }
    end

    app = UI.app{
        title = "Checklists",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            if #lists == 0 then view = "lists" end
            a.title = view == "lists" and "Lists" or "Checklists"
            return view == "lists" and buildLists(bw, bh) or buildItems(bw, bh)
        end,
        on_swipe = function(dir)
            if view == "items" then
                if dir == "west" then page = page + 1; app:rebuild()
                elseif dir == "east" and page > 1 then page = page - 1; app:rebuild() end
            end
        end,
    }
end

return __kt_app
