-- kobotools: month calendar with short notes per day
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

-- ENGINE START
-- Pure calendar arithmetic (no os.time, so no time zone or DST effects).
local function daysIn(y, m)
    if m == 2 then return (y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) and 29 or 28 end
    return (m == 4 or m == 6 or m == 9 or m == 11) and 30 or 31
end
local function weekday(y, m, d) -- 0 = Sunday
    if m < 3 then y = y - 1 end
    local t = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
    return (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + t[m] + d) % 7
end
local function addMonths(y, m, delta)
    local k = m - 1 + delta
    return y + math.floor(k / 12), k % 12 + 1
end
-- month grid: blank cells before day 1, days in the month, rows of 7 needed
local function grid(y, m, mon_first)
    local wd = weekday(y, m, 1)
    local offset = mon_first and (wd + 6) % 7 or wd
    local nd = daysIn(y, m)
    return offset, nd, math.ceil((offset + nd) / 7)
end
-- ENGINE END

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Geom = require("ui/geometry")
    local Blitbuffer = require("ffi/blitbuffer")

    local settings = UI.settings(KT, "calendar")
    local notes = settings:readSetting("notes")
    if type(notes) ~= "table" then notes = {} end
    local mon_first = settings:readSetting("mon_first")
    if mon_first == nil then mon_first = true end

    local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August",
        "September", "October", "November", "December" }
    local WD = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }

    local t0 = os.date("*t")
    local cur = { y = t0.year, m = t0.month }
    local sel -- selected day table {y,m,d} when in day view
    local page = 1
    local app

    local function save()
        settings:saveSetting("notes", notes)
        settings:saveSetting("mon_first", mon_first)
        settings:flush()
    end
    local function key(y, m, d) return string.format("%04d-%02d-%02d", y, m, d) end
    local function todayKey() local t = os.date("*t"); return key(t.year, t.month, t.day) end
    local function shiftMonth(delta) cur.y, cur.m = addMonths(cur.y, cur.m, delta) end
    local function noteList(k) return notes[k] or {} end
    local function prettyDate(d)
        local wd = weekday(d.y, d.m, d.d)
        return string.format("%s %d %s %d", WD[wd + 1], d.d, MONTHS[d.m], d.y)
    end

    ---------------------------------------------------------------- month view
    local function buildMonth(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local cw = math.floor(inner / 7)
        local tk = todayKey()

        local nav = UI.hrow({
            UI.btn{ text = "<", w = 150, h = 96, size = 40, cb = function() shiftMonth(-1); app:rebuild() end },
            UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = inner - 2 * 150 - 2 * 12, h = 96 },
                UI.text(MONTHS[cur.m] .. " " .. cur.y, 40, { bold = true }) }, inner - 2 * 150 - 2 * 12, 96),
            UI.btn{ text = ">", w = 150, h = 96, size = 40, cb = function() shiftMonth(1); app:rebuild() end },
        }, 12)

        local head = {}
        for i = 0, 6 do
            local wd = mon_first and (i + 1) % 7 or i
            head[#head + 1] = CenterContainer:new{ dimen = Geom:new{ w = cw, h = 56 },
                UI.text(WD[wd + 1], 26, { bold = true, fg = Blitbuffer.COLOR_GRAY_5 }) }
        end

        local offset, ndays, nrows = grid(cur.y, cur.m, mon_first)
        local ch = math.min(170, math.floor(840 / nrows))
        local rows = {}
        local day = 1 - offset
        for r = 1, nrows do
            local cells = {}
            for c = 1, 7 do
                if day >= 1 and day <= ndays then
                    local d = day
                    local k = key(cur.y, cur.m, d)
                    local is_today = (k == tk)
                    local has = notes[k] and #notes[k] > 0
                    local fg = is_today and UI.WHITE or UI.BLACK
                    local lbl = UI.vcol({
                        CenterContainer:new{ dimen = Geom:new{ w = cw - 10, h = ch - 6 - 54 }, UI.text(tostring(d), 36, { bold = true, fg = fg }) },
                        CenterContainer:new{ dimen = Geom:new{ w = cw - 10, h = 36 },
                            UI.text(has and "\u{25cf}" or " ", 22, { fg = fg }) },
                    }, 0)
                    cells[#cells + 1] = UI.btn{ widget = lbl, w = cw - 6, h = ch - 6, border = is_today and 3 or 2,
                        radius = 8, dark = is_today, cb = function() sel = { y = cur.y, m = cur.m, d = d }; page = 1; app:rebuild() end }
                else
                    cells[#cells + 1] = UI.hspace(cw - 6)
                end
                if c < 7 then cells[#cells + 1] = UI.hspace(6) end
                day = day + 1
            end
            rows[#rows + 1] = UI.vcol({ UI.hrow(cells, 0), UI.vspace(6) }, 0)
        end

        -- notes of this month (first few)
        local lines = {}
        local count = 0
        for d = 1, ndays do
            local l = notes[key(cur.y, cur.m, d)]
            if l then
                for _, n in ipairs(l) do
                    count = count + 1
                    if #lines < 3 then
                        lines[#lines + 1] = UI.text(d .. ".  " .. n, 28, { max_width = inner, bold = false })
                    end
                end
            end
        end
        if count > #lines then lines[#lines + 1] = UI.text("+ " .. (count - #lines) .. " more this month", 24, { fg = UI.GRAY }) end
        if count == 0 then lines[1] = UI.text("No notes this month. Tap a day to add one.", 26, { fg = UI.GRAY }) end

        local foot = UI.hrow({
            UI.btn{ text = "Today", w = math.floor(inner / 2) - 6, h = 84, size = 28,
                cb = function() cur.y, cur.m = t0.year, t0.month; local t = os.date("*t"); cur.y, cur.m = t.year, t.month; app:rebuild() end },
            UI.btn{ text = "Week starts: " .. (mon_first and "Mon" or "Sun"), w = inner - math.floor(inner / 2) - 6, h = 84, size = 26,
                cb = function() mon_first = not mon_first; save(); app:rebuild() end },
        }, 12)

        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(10), nav, UI.vspace(8), UI.hrow(head, 0), UI.vcol(rows, 0), UI.vspace(6),
                UI.vcol(lines, 4), UI.vspace(10), foot }, 0) }
    end

    ---------------------------------------------------------------- day view
    local function addNote()
        UI.input{ title = "Note for " .. prettyDate(sel), hint = "Short note", ok = "Add", cb = function(t)
            t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if t == "" then return end
            local k = key(sel.y, sel.m, sel.d)
            notes[k] = notes[k] or {}
            table.insert(notes[k], t)
            save(); app:rebuild()
        end }
    end
    local function editNote(k, i)
        UI.input{ title = "Edit note", text = notes[k][i], cb = function(t)
            t = (t or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if t == "" then return end
            notes[k][i] = t
            save(); app:rebuild()
        end }
    end
    local function delNote(k, i)
        table.remove(notes[k], i)
        if #notes[k] == 0 then notes[k] = nil end
        save(); app:rebuild()
    end

    local function buildDay(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local k = key(sel.y, sel.m, sel.d)
        local list = noteList(k)
        local row_h = 130
        local per = math.max(1, math.floor((bh - 100 - 120 - 100 - 90) / row_h))
        local pages = math.max(1, math.ceil(#list / per))
        if page > pages then page = pages end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#list, page * per) do
            local lbl = UI.text(list[i], 32, { max_width = inner - 220, bold = false })
            rows[#rows + 1] = UI.vcol({
                UI.hrow({
                    UI.tappable(lbl, inner - 160, row_h - 6, function() editNote(k, i) end),
                    UI.btn{ text = "Del", w = 140, h = 80, size = 28, cb = function() delNote(k, i) end },
                }, 0),
                UI.hline(inner),
            }, 0)
        end
        if #list == 0 then rows[1] = UI.text("No notes for this day.", 30, { fg = UI.GRAY }) end
        local top = UI.hrow({
            UI.btn{ text = "< Month", w = math.floor(inner * 0.4), h = 96, size = 28,
                cb = function() sel = nil; app:rebuild() end },
            UI.btn{ text = "+ Add note", w = inner - math.floor(inner * 0.4) - 12, h = 96, size = 32, dark = true, cb = addNote },
        }, 12)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), top, UI.vspace(14),
                UI.text(prettyDate(sel), 36, { bold = true, max_width = inner }), UI.vspace(10),
                UI.fixed(UI.vcol(rows, 0), inner, per * row_h),
                UI.vspace(10), UI.pager(inner, 90, page, pages, function(p) page = p; app:rebuild() end) }, 0) }
    end

    app = UI.app{
        title = "Calendar",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            a.title = sel and "Day notes" or "Calendar"
            return sel and buildDay(bw, bh) or buildMonth(bw, bh)
        end,
        on_swipe = function(dir)
            if sel then return end
            if dir == "west" then shiftMonth(1); app:rebuild()
            elseif dir == "east" then shiftMonth(-1); app:rebuild() end
        end,
    }
end
