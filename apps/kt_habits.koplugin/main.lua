-- kobotools: habit tracker (tap a day to mark it done, 7-day grid, streaks)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.habits = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Geom = require("ui/geometry")
    local Blitbuffer = require("ffi/blitbuffer")

    local settings = UI.settings(KT, "habits")
    local habits = settings:readSetting("habits")
    if type(habits) ~= "table" then habits = {} end
    local page = 1
    local app

    local function save() settings:saveSetting("habits", habits); settings:flush() end

    local WD = { "Su", "Mo", "Tu", "We", "Th", "Fr", "Sa" }
    local function noon() local t = os.date("*t"); return os.time{ year = t.year, month = t.month, day = t.day, hour = 12 } end
    local function keyAt(base, back) return os.date("%Y-%m-%d", base - back * 86400) end
    local function dayNum(k)
        local y, m, d = k:match("^(%d+)-(%d+)-(%d+)$")
        return math.floor(os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 } / 86400 + 0.5)
    end

    -- current streak (today may still be pending) and best streak
    local function streaks(h, base)
        local cur, back = 0, 0
        if not h.done[keyAt(base, 0)] then back = 1 end
        while h.done[keyAt(base, back)] do cur = cur + 1; back = back + 1 end
        local nums = {}
        for k, v in pairs(h.done) do if v then nums[#nums + 1] = dayNum(k) end end
        table.sort(nums)
        local best, run, prev = 0, 0, nil
        for _, n in ipairs(nums) do
            run = (prev and n == prev + 1) and run + 1 or 1
            if run > best then best = run end
            prev = n
        end
        return cur, best
    end

    local function addHabit()
        UI.input{ title = "New habit", hint = "e.g. Read 20 pages", ok = "Add", cb = function(t)
            t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if t == "" then return end
            table.insert(habits, { name = t, done = {} })
            save(); app:rebuild()
        end }
    end
    local function habitSheet(i)
        local h = habits[i]
        local items = {
            { text = "Rename", cb = function()
                UI.input{ title = "Rename habit", text = h.name, cb = function(t)
                    t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
                    if t == "" then return end
                    h.name = t; save(); app:rebuild()
                end }
            end },
            { text = "Delete habit", cb = function()
                UI.confirm("Delete \"" .. h.name .. "\" and its history?", "Delete", function()
                    table.remove(habits, i); save(); app:rebuild()
                end)
            end },
        }
        if i > 1 then table.insert(items, 1, { text = "Move up", cb = function()
            habits[i], habits[i - 1] = habits[i - 1], habits[i]; save(); app:rebuild() end }) end
        UI.sheet(h.name, items)
    end

    local function build(_a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local base = noon()
        local today = keyAt(base, 0)
        local cw = math.floor(inner / 7)
        local done_today = 0
        for _, h in ipairs(habits) do if h.done[today] then done_today = done_today + 1 end end

        local top = UI.hrow({
            UI.btn{ text = "+ New habit", w = math.floor(inner * 0.5), h = 96, size = 32, dark = true, cb = addHabit },
            UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = inner - math.floor(inner * 0.5) - 12, h = 96 },
                UI.text(#habits > 0 and (done_today .. "/" .. #habits .. " done today") or "", 30, { bold = true }) },
                inner - math.floor(inner * 0.5) - 12, 96),
        }, 12)

        -- day header (oldest .. today)
        local head = {}
        for i = 6, 0, -1 do
            local t = os.date("*t", base - i * 86400)
            local wd = tonumber(os.date("%w", base - i * 86400))
            head[#head + 1] = CenterContainer:new{ dimen = Geom:new{ w = cw, h = 112 },
                UI.vcol({ UI.text(WD[wd + 1], 24, { bold = i == 0, fg = i == 0 and UI.BLACK or Blitbuffer.COLOR_GRAY_5 }),
                          UI.text(tostring(t.day), 28, { bold = i == 0, fg = i == 0 and UI.BLACK or Blitbuffer.COLOR_GRAY_5 }) }, 0, "center") }
        end

        local row_h = 205
        local per = math.max(1, math.floor((bh - 96 - 112 - 100 - 6 * 12 - 40) / row_h))
        local pages = math.max(1, math.ceil(#habits / per))
        if page > pages then page = pages end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#habits, page * per) do
            local h = habits[i]
            local cur, best = streaks(h, base)
            local title = UI.tappable(UI.text(h.name, 34, { bold = true, max_width = inner - 330 }), inner - 320, 80,
                function() habitSheet(i) end, function() habitSheet(i) end)
            local streak = UI.text(cur .. " day" .. (cur == 1 and "" or "s") .. (best > cur and ("  best " .. best) or ""), 26,
                { fg = Blitbuffer.COLOR_GRAY_5, max_width = 310 })
            local cells = {}
            for back = 6, 0, -1 do
                local k = keyAt(base, back)
                local on = h.done[k]
                local is_today = back == 0
                cells[#cells + 1] = UI.btn{ text = on and "\u{2713}" or "", w = cw - 8, h = 100, size = 48,
                    dark = on, border = is_today and 5 or 2, radius = 8,
                    cb = function()
                        if on then h.done[k] = nil else h.done[k] = true end
                        save(); app:rebuild()
                    end }
                if back > 0 then cells[#cells + 1] = UI.hspace(8) end
            end
            rows[#rows + 1] = UI.vcol({
                UI.hrow({ title, UI.fixed(streak, 320, 80) }, 0),
                UI.hrow(cells, 0),
                UI.vspace(8),
                UI.hline(inner),
                UI.vspace(12),
            }, 0)
        end
        if #habits == 0 then
            rows[1] = UI.para("No habits yet.\nTap \"+ New habit\" to start tracking, then tap a square to mark a day done.", 30, inner, { fg = UI.GRAY })
        end
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(12), top, UI.vspace(8), UI.hrow(head, 0), UI.fixed(UI.vcol(rows, 0), inner, per * row_h),
                UI.vspace(6), UI.pager(inner, 90, page, pages, function(p) page = p; app:rebuild() end) }, 0) }
    end

    app = UI.app{
        title = "Habits",
        on_exit = on_close,
        before_exit = save,
        build = build,
        on_swipe = function(dir)
            if dir == "west" then page = page + 1; app:rebuild()
            elseif dir == "east" and page > 1 then page = page - 1; app:rebuild() end
        end,
    }
end

return WidgetContainer:extend{ name = "kt_habits", is_doc_only = false }
