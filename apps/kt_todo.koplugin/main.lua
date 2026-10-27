-- kobotools: To-do lists (add / edit / delete / check off, multiple lists)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.todo = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Blitbuffer = require("ffi/blitbuffer")

    local settings = UI.settings(KT, "todo")
    local lists = settings:readSetting("lists")
    if type(lists) ~= "table" or #lists == 0 then
        lists = { { name = "To-do", items = {} } }
    end
    local current = settings:readSetting("current") or 1
    if not lists[current] then current = 1 end

    local view = "items" -- or "lists"
    local page = 1
    local app

    local function save()
        settings:saveSetting("lists", lists)
        settings:saveSetting("current", current)
        settings:flush()
    end

    -- Items in display order: open ones first, done ones at the bottom (stable).
    local function ordered(list)
        local open, done = {}, {}
        for _, it in ipairs(list.items) do
            if it.done then table.insert(done, it) else table.insert(open, it) end
        end
        for _, it in ipairs(done) do table.insert(open, it) end
        return open
    end
    local function counts(list)
        local d = 0
        for _, it in ipairs(list.items) do if it.done then d = d + 1 end end
        return d, #list.items
    end
    local function remove(list, item)
        for i, it in ipairs(list.items) do
            if it == item then table.remove(list.items, i) return end
        end
    end

    local function addItem()
        UI.input{ title = "New task", hint = "What needs doing?", ok = "Add", cb = function(t)
            t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if t == "" then return end
            table.insert(lists[current].items, { text = t, done = false })
            page = 1
            save(); app:rebuild()
        end }
    end

    local function editItem(item)
        UI.input{ title = "Edit task", text = item.text, cb = function(t)
            t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if t == "" then return end
            item.text = t
            save(); app:rebuild()
        end }
    end

    local function itemSheet(item)
        UI.sheet(item.text, {
            { text = item.done and "Mark as not done" or "Mark as done", cb = function()
                item.done = not item.done; save(); app:rebuild() end },
            { text = "Edit", cb = function() editItem(item) end },
            { text = "Delete", cb = function()
                remove(lists[current], item); save(); app:rebuild() end },
        })
    end

    local function newList()
        UI.input{ title = "New list", hint = "List name", ok = "Create", cb = function(t)
            t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if t == "" then return end
            table.insert(lists, { name = t, items = {} })
            current = #lists; page = 1; view = "items"
            save(); app:rebuild()
        end }
    end

    local function listSheet(idx)
        local l = lists[idx]
        UI.sheet(l.name, {
            { text = "Rename", cb = function()
                UI.input{ title = "Rename list", text = l.name, cb = function(t)
                    t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
                    if t == "" then return end
                    l.name = t; save(); app:rebuild()
                end }
            end },
            { text = "Delete list", cb = function()
                if #lists <= 1 then UI.info("Can't delete the last list.") return end
                UI.confirm("Delete list \"" .. l.name .. "\" and all its tasks?", "Delete", function()
                    table.remove(lists, idx)
                    if current > #lists then current = #lists end
                    save(); app:rebuild()
                end)
            end },
        })
    end

    local function clearDone()
        local l = lists[current]
        local d = counts(l)
        if d == 0 then UI.info("No completed tasks.", 2) return end
        UI.confirm("Remove " .. d .. " completed task" .. (d == 1 and "" or "s") .. "?", "Clear", function()
            local keep = {}
            for _, it in ipairs(l.items) do if not it.done then table.insert(keep, it) end end
            l.items = keep
            save(); app:rebuild()
        end)
    end

    local function buildItems(bw, bh)
        local m = UI.margin
        local list = lists[current]
        local d, n = counts(list)
        local inner = bw - 2 * m
        local toolbar_h, foot_h, row_h = 100, 100, 112
        local head_h = 60
        local avail = bh - toolbar_h - foot_h - head_h - 7 * 14 - 30
        local per = math.max(1, math.floor(avail / row_h))
        local data = ordered(list)
        local pages = math.max(1, math.ceil(#data / per))
        if page > pages then page = pages end

        local rows = {}
        for i = (page - 1) * per + 1, math.min(#data, page * per) do
            local it = data[i]
            local box = UI.btn{ text = it.done and "\u{2713}" or "", w = 76, h = 76, size = 44, border = 4,
                radius = 8, cb = function() it.done = not it.done; save(); app:rebuild() end }
            local label = UI.text(it.text, 32, { max_width = inner - 76 - 130 - 40, bold = false,
                fg = it.done and Blitbuffer.COLOR_GRAY_7 or UI.BLACK })
            local text_btn = UI.tappable(label, inner - 76 - 130 - 30, row_h - 6, function() itemSheet(it) end,
                function() itemSheet(it) end)
            local more = UI.btn{ text = "...", w = 110, h = 76, size = 30, cb = function() itemSheet(it) end }
            table.insert(rows, UI.vcol({
                UI.hrow({ box, UI.hspace(14), text_btn, more }, 0),
                UI.vspace(4),
                UI.hline(inner),
            }, 0))
        end
        if #data == 0 then
            table.insert(rows, UI.vspace(60))
            table.insert(rows, UI.text("No tasks yet. Tap \"+ Add\".", 32, { fg = UI.GRAY }))
        end

        local toolbar = UI.hrow({
            UI.btn{ text = "Lists", w = math.floor(inner * 0.26), h = toolbar_h, size = 30,
                cb = function() view = "lists"; page = 1; app:rebuild() end },
            UI.btn{ text = "+ Add", w = math.floor(inner * 0.36), h = toolbar_h, size = 34, dark = true, cb = addItem },
            UI.btn{ text = "Clear done" .. (d > 0 and (" (" .. d .. ")") or ""), w = inner - math.floor(inner * 0.26) - math.floor(inner * 0.36) - 24,
                h = toolbar_h, size = 26, enabled = d > 0, cb = clearDone },
        }, 12)

        local head = UI.hrow({
            UI.text(list.name, 34, { bold = true, max_width = inner - 260 }),
            UI.hspace(20),
            UI.text(d .. "/" .. n .. " done", 26, { fg = UI.GRAY }),
        }, 0)

        local body = UI.vcol({
            UI.vspace(14), toolbar, UI.vspace(14), head, UI.vspace(0),
        }, 0)
        local list_col = UI.vcol(rows, 0)
        -- Fixed-height list area so the pager stays put.
        local FrameContainer = require("ui/widget/container/framecontainer")
        local area = UI.fixed(list_col, inner, per * row_h + 14)
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ body, UI.vspace(10), area, UI.vspace(14), foot }, 0) }
    end

    local function buildLists(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local FrameContainer = require("ui/widget/container/framecontainer")
        local row_h, foot_h = 150, 100
        local per = math.max(1, math.floor((bh - 100 - foot_h - 80) / row_h))
        local pages = math.max(1, math.ceil(#lists / per))
        if page > pages then page = pages end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#lists, page * per) do
            local l = lists[i]
            local d, n = counts(l)
            local mark = (i == current) and "\u{2022} " or ""
            local label = UI.vcol({
                UI.text(mark .. l.name, 34, { bold = i == current, max_width = inner - 280 }),
                UI.text(d .. "/" .. n .. " done", 24, { fg = UI.GRAY }),
            }, 4)
            table.insert(rows, UI.vcol({
                UI.hrow({
                    UI.tappable(label, inner - 140, row_h - 8, function()
                        current = i; view = "items"; page = 1; save(); app:rebuild() end),
                    UI.btn{ text = "...", w = 110, h = 76, size = 30, cb = function() listSheet(i) end },
                }, 0),
                UI.hline(inner),
            }, 0))
        end
        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 10)
        local top = UI.hrow({
            UI.btn{ text = "< Back", w = math.floor(inner * 0.4), h = 90, size = 28,
                cb = function() view = "items"; page = 1; app:rebuild() end },
            UI.btn{ text = "+ New list", w = inner - math.floor(inner * 0.4) - 12, h = 90, size = 30, dark = true, cb = newList },
        }, 12)
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), top, UI.vspace(14), area, UI.vspace(14), foot }, 0) }
    end

    app = UI.app{
        title = "To-do",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            a.title = view == "lists" and "Lists" or "To-do"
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

return WidgetContainer:extend{ name = "kt_todo", is_doc_only = false }
