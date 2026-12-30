-- kobotools: expense tracker (monthly list, per-category totals with bar chart, CSV export)
-- State (expenses, currency, custom categories) lives in KT.dataDir("expenses")/state.lua.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
-- first n bytes of s, never ending inside a UTF-8 character
local function ucut(s, n)
    if #s <= n then return s end
    while n > 0 and (s:byte(n + 1) or 0) >= 0x80 and (s:byte(n + 1) or 0) < 0xC0 do n = n - 1 end
    return s:sub(1, n)
end

-- ENGINE START
local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- 1234567.5 -> "$1,234,567.50" (sign first, a space after a currency written in letters)
local function moneyFmt(v, currency)
    local int, frac = string.format("%.2f", math.abs(v)):match("^(%d+)%.(%d+)$")
    local neg = v < 0 and (int ~= "0" or frac ~= "00")
    int = (int:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
    local sep = currency:match("%a$") and " " or ""
    return (neg and "-" or "") .. currency .. sep .. int .. "." .. frac
end

-- typed amount -> number rounded to cents, or nil; "12,50" works like "12.50"
local function parseAmount(s)
    s = trim(s):gsub(",", "."):gsub("%s", "")
    local v = tonumber(s)
    if not v or v <= 0 or v > 1e9 then return nil end
    -- the tiny nudge rounds typed halves up (1.005 is stored as 1.00499999... in binary)
    v = math.floor(v * 100 + 0.5 + 1e-7) / 100
    if v <= 0 then return nil end
    return v
end

-- "YYYY-MM-DD" naming a real day (Feb 29 only in leap years)
local function validDate(s)
    local y, m, d = (s or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y then return false end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if m < 1 or m > 12 or d < 1 then return false end
    local dim = (m == 2) and ((y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) and 29 or 28)
        or ((m == 4 or m == 6 or m == 9 or m == 11) and 30 or 31)
    return d <= dim
end

-- sum of amounts, added in whole cents so many entries never drift
local function sumCents(list, get)
    local c = 0
    for _, x in ipairs(list) do c = c + math.floor((get(x) or 0) * 100 + 0.5) end
    return c / 100
end
-- ENGINE END

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Blitbuffer = require("ffi/blitbuffer")
    local ButtonDialog = require("ui/widget/buttondialog")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local Geom = require("ui/geometry")
    local UIManager = require("ui/uimanager")
    local Widget = require("ui/widget/widget")

    local settings = UI.settings(KT, "expenses")
    local expenses = settings:readSetting("expenses")
    if type(expenses) ~= "table" then expenses = {} end
    local currency = settings:readSetting("currency") or "$"
    local custom = settings:readSetting("custom")
    if type(custom) ~= "table" then custom = {} end

    local PRESETS = { "Food", "Transport", "Home", "Bills", "Health", "Shopping", "Fun", "Other" }
    local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August",
        "September", "October", "November", "December" }

    local now = os.date("*t")
    local year, month = now.year, now.month
    local view = "list" -- or "totals"
    local page = 1
    local app

    local function save()
        settings:saveSetting("expenses", expenses)
        settings:saveSetting("currency", currency)
        settings:saveSetting("custom", custom)
        settings:flush()
    end

    ---------------------------------------------------------------- helpers
    local function money(v) return moneyFmt(v, currency) end

    local function monthKey() return string.format("%04d-%02d", year, month) end

    -- entries of the shown month, newest first, plus total
    local function monthEntries()
        local key, out = monthKey(), {}
        for i, e in ipairs(expenses) do
            if e.date:sub(1, 7) == key then
                out[#out + 1] = { e = e, i = i }
            end
        end
        local total = sumCents(out, function(x) return x.e.amount end)
        table.sort(out, function(a, b)
            if a.e.date ~= b.e.date then return a.e.date > b.e.date end
            return a.i > b.i
        end)
        return out, total
    end

    local function categories()
        local list = {}
        for _, c in ipairs(PRESETS) do list[#list + 1] = c end
        for _, c in ipairs(custom) do list[#list + 1] = c end
        return list
    end

    local function rememberCategory(c)
        for _, p in ipairs(categories()) do if p == c then return end end
        custom[#custom + 1] = c
    end

    local function csvEscape(s)
        s = tostring(s or "")
        if s:find('[",\n]') then s = '"' .. s:gsub('"', '""') .. '"' end
        return s
    end

    local function exportCsv(only_month)
        local rows = {}
        for _, e in ipairs(expenses) do
            if not only_month or e.date:sub(1, 7) == only_month then rows[#rows + 1] = e end
        end
        table.sort(rows, function(a, b) return a.date < b.date end)
        local path = KT.dataDir("expenses") .. "/expenses-" .. (only_month or "all") .. ".csv"
        local f = io.open(path, "w")
        if not f then UI.info("Could not write " .. path) return end
        f:write("date,amount,category,note\n")
        for _, e in ipairs(rows) do
            f:write(string.format("%s,%.2f,%s,%s\n", e.date, e.amount, csvEscape(e.cat), csvEscape(e.note)))
        end
        f:close()
        UI.info("Exported " .. #rows .. " entries to\n" .. path)
    end

    -- Category picker: two buttons per row.
    local function pickCategory(title, cb)
        local d
        local cats = categories()
        local rows, row = {}, {}
        for _, c in ipairs(cats) do
            row[#row + 1] = { text = c, callback = function() UIManager:close(d); cb(c) end }
            if #row == 2 then rows[#rows + 1] = row; row = {} end
        end
        if #row > 0 then rows[#rows + 1] = row end
        rows[#rows + 1] = {{ text = "+ Custom category...", callback = function()
            UIManager:close(d)
            UI.input{ title = "New category", hint = "Category name", ok = "Use", cb = function(t)
                t = trim(t)
                if t == "" then return end
                if #t > 24 then t = ucut(t, 24) end
                rememberCategory(t)
                cb(t)
            end }
        end }}
        rows[#rows + 1] = {{ text = "Cancel", callback = function() UIManager:close(d) end }}
        d = ButtonDialog:new{ title = title, title_align = "center", buttons = rows }
        UIManager:show(d)
    end

    ---------------------------------------------------------------- actions
    local function addExpense()
        UI.input{ title = "Amount (" .. currency .. ")", hint = "e.g. 12.50", ok = "Next", number = true, cb = function(t)
            local amt = parseAmount(t)
            if not amt then UI.info("Enter a positive amount.", 2) return end
            pickCategory("Category", function(cat)
                UI.input{ title = money(amt) .. " - " .. cat, hint = "Note (optional)", ok = "Add", cb = function(note)
                    local date = os.date("%Y-%m-%d")
                    -- when browsing another month, file the entry on the 1st of that month
                    if date:sub(1, 7) ~= monthKey() then date = monthKey() .. "-01" end
                    table.insert(expenses, { date = date, amount = amt, cat = cat, note = trim(note) })
                    save(); page = 1; app:rebuild()
                end }
            end)
        end }
    end

    local function entrySheet(e)
        local head = e.date .. "  " .. money(e.amount) .. "  " .. e.cat
        UI.sheet(head, {
            { text = "Edit amount", cb = function()
                UI.input{ title = "Amount", text = string.format("%.2f", e.amount), number = true, cb = function(t)
                    local amt = parseAmount(t)
                    if not amt then UI.info("Enter a positive amount.", 2) return end
                    e.amount = amt; save(); app:rebuild()
                end }
            end },
            { text = "Change category", cb = function()
                pickCategory("Category", function(c) e.cat = c; save(); app:rebuild() end)
            end },
            { text = "Edit note", cb = function()
                UI.input{ title = "Note", text = e.note or "", cb = function(t)
                    e.note = trim(t); save(); app:rebuild()
                end }
            end },
            { text = "Change date", cb = function()
                UI.input{ title = "Date (YYYY-MM-DD)", text = e.date, cb = function(t)
                    t = trim(t)
                    if not validDate(t) then UI.info("Use the form YYYY-MM-DD.", 2) return end
                    e.date = t; save(); app:rebuild()
                end }
            end },
            { text = "Delete", cb = function()
                UI.confirm("Delete this " .. money(e.amount) .. " expense?", "Delete", function()
                    for i, x in ipairs(expenses) do
                        if x == e then table.remove(expenses, i) break end
                    end
                    save(); app:rebuild()
                end)
            end },
        })
    end

    local function setCurrency(sym)
        currency = sym; save(); app:rebuild()
    end

    local function menuSheet()
        UI.sheet("Expenses", {
            { text = "Currency symbol (" .. currency .. ")", cb = function()
                local d
                local rows = {}
                local row = {}
                for _, s in ipairs({ "$", "\u{20AC}", "\u{00A3}", "\u{00A5}", "kr", "CHF", "\u{20BD}", "zl" }) do
                    row[#row + 1] = { text = s, callback = function() UIManager:close(d); setCurrency(s) end }
                    if #row == 4 then rows[#rows + 1] = row; row = {} end
                end
                if #row > 0 then rows[#rows + 1] = row end
                rows[#rows + 1] = {{ text = "Other...", callback = function()
                    UIManager:close(d)
                    UI.input{ title = "Currency symbol", text = currency, cb = function(t)
                        t = trim(t)
                        if t == "" or #t > 5 then UI.info("Use 1 to 5 characters.", 2) return end
                        setCurrency(t)
                    end }
                end }}
                rows[#rows + 1] = {{ text = "Cancel", callback = function() UIManager:close(d) end }}
                d = ButtonDialog:new{ title = "Currency symbol", title_align = "center", buttons = rows }
                UIManager:show(d)
            end },
            { text = "Export this month (CSV)", cb = function() exportCsv(monthKey()) end },
            { text = "Export everything (CSV)", cb = function() exportCsv(nil) end },
        })
    end

    local function shiftMonth(d)
        month = month + d
        if month < 1 then month = 12; year = year - 1 end
        if month > 12 then month = 1; year = year + 1 end
        page = 1
        app:rebuild()
    end

    ---------------------------------------------------------------- bar chart widget
    local function barWidget(w, h, frac)
        local b = Widget:new{ dimen = Geom:new{ w = w, h = h } }
        function b:getSize() return Geom:new{ w = w, h = h } end
        function b:paintTo(bb, x, y)
            self.dimen.x, self.dimen.y = x, y
            bb:paintRect(x, y, w, h, Blitbuffer.COLOR_GRAY_E)          -- track
            bb:paintBorder(x, y, w, h, 2, Blitbuffer.COLOR_GRAY_9)     -- outline
            local fill = math.floor((w - 4) * frac + 0.5)
            if frac > 0 then fill = math.max(fill, 4) end
            bb:paintRect(x + 2, y + 2, fill, h - 4, Blitbuffer.COLOR_BLACK)
        end
        return b
    end

    ---------------------------------------------------------------- views
    local function right(widget, w, h)
        return RightContainer:new{ dimen = Geom:new{ w = w, h = h }, widget }
    end

    local function build(_a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local entries, total = monthEntries()

        local tw1 = math.floor(inner * 0.30)
        local tw2 = math.floor(inner * 0.20)
        local tw3 = math.floor(inner * 0.24)
        local toolbar = UI.hrow({
            UI.btn{ text = "+ Add", w = tw1, h = 96, size = 34, dark = true, cb = addExpense },
            UI.btn{ text = "List", w = tw2, h = 96, size = 28, dark = view == "list",
                cb = function() view = "list"; page = 1; app:rebuild() end },
            UI.btn{ text = "Totals", w = tw3, h = 96, size = 28, dark = view == "totals",
                cb = function() view = "totals"; page = 1; app:rebuild() end },
            UI.btn{ text = "More", w = inner - tw1 - tw2 - tw3 - 36, h = 96, size = 28, cb = menuSheet },
        }, 12)

        local navw = 130
        local Center = require("ui/widget/container/centercontainer")
        local nav = UI.hrow({
            UI.btn{ text = "<", w = navw, h = 120, size = 34, cb = function() shiftMonth(-1) end },
            Center:new{ dimen = Geom:new{ w = inner - 2 * navw, h = 120 }, UI.vcol({
                UI.text(MONTHS[month] .. " " .. year, 32, { bold = true }),
                UI.text(money(total) .. "  \u{00B7}  " .. #entries .. (#entries == 1 and " entry" or " entries"), 22,
                    { fg = UI.GRAY, max_width = inner - 2 * navw - 40 }),
            }, 2, "center") },
            UI.btn{ text = ">", w = navw, h = 120, size = 34, cb = function() shiftMonth(1) end },
        }, 0)

        local rows = {}
        local pages, row_h, per
        local chrome = 96 + 120 + 90 + 5 * 12 + 40
        if view == "list" then
            row_h = 140
            per = math.max(1, math.floor((bh - chrome) / row_h))
            pages = math.max(1, math.ceil(#entries / per))
            if page > pages then page = pages end
            local amt_w, day_w = 270, 90
            local mid_w = inner - 30 - amt_w - day_w
            for i = (page - 1) * per + 1, math.min(#entries, page * per) do
                local e = entries[i].e
                local day = tonumber(e.date:sub(9, 10))
                local mid = UI.hrow({
                    UI.fixed(UI.text(tostring(day), 32, { bold = true }), day_w, 60),
                    UI.vcol({
                        UI.text(e.cat, 28, { bold = true, max_width = mid_w - 10 }),
                        UI.text(e.note ~= "" and e.note or "-", 21, { fg = UI.GRAY, max_width = mid_w - 10 }),
                    }, 0),
                }, 0)
                local amount = right(UI.text(money(e.amount), 32, { bold = true, max_width = amt_w - 20 }), amt_w, 60)
                rows[#rows + 1] = UI.vcol({
                    UI.tappable(UI.hrow({ UI.fixed(mid, day_w + mid_w, 128), amount }, 0), inner, row_h - 6, function() entrySheet(e) end,
                        function() entrySheet(e) end),
                    UI.hline(inner, Blitbuffer.COLOR_LIGHT_GRAY),
                }, 0)
            end
            if #entries == 0 then
                rows[#rows + 1] = UI.vspace(60)
                rows[#rows + 1] = UI.text("No expenses this month. Tap \"+ Add\".", 30, { fg = UI.GRAY, max_width = inner })
            end
        else
            -- totals per category, biggest first
            local sums, order = {}, {}
            for _, x in ipairs(entries) do
                local c = x.e.cat
                if not sums[c] then sums[c] = { n = 0, items = {} }; order[#order + 1] = c end
                sums[c].n = sums[c].n + 1
                sums[c].items[#sums[c].items + 1] = x.e.amount
            end
            for _, c in ipairs(order) do sums[c].sum = sumCents(sums[c].items, function(a) return a end) end
            table.sort(order, function(a, b)
                if sums[a].sum ~= sums[b].sum then return sums[a].sum > sums[b].sum end
                return a < b
            end)
            row_h = 130
            per = math.max(1, math.floor((bh - chrome) / row_h))
            pages = math.max(1, math.ceil(#order / per))
            if page > pages then page = pages end
            local top = order[1] and sums[order[1]].sum or 1
            for i = (page - 1) * per + 1, math.min(#order, page * per) do
                local c = order[i]
                local s = sums[c]
                local pct = total > 0 and math.floor(s.sum / total * 100 + 0.5) or 0
                local amt_w = 460
                rows[#rows + 1] = UI.fixed(UI.vcol({
                    UI.hrow({
                        UI.fixed(UI.text(c .. "  (" .. s.n .. ")", 30, { bold = true, max_width = inner - amt_w - 10 }), inner - amt_w, 60),
                        right(UI.text(money(s.sum) .. "  " .. pct .. "%", 28, { max_width = amt_w }), amt_w, 60),
                    }, 0),
                    UI.vspace(6),
                    barWidget(inner, 30, s.sum / top),
                }, 0), inner, row_h)
            end
            if #order == 0 then
                rows[#rows + 1] = UI.vspace(60)
                rows[#rows + 1] = UI.text("Nothing to total this month.", 30, { fg = UI.GRAY, max_width = inner })
            end
        end

        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 6)
        local foot = UI.pager(inner, 90, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(12), toolbar, UI.vspace(12), nav, UI.vspace(12), area, UI.vspace(12), foot }, 0) }
    end

    app = UI.app{
        title = "Expenses",
        on_exit = on_close,
        before_exit = save,
        build = build,
        on_swipe = function(dir)
            if dir == "west" then page = page + 1; app:rebuild()
            elseif dir == "east" and page > 1 then page = page - 1; app:rebuild() end
        end,
    }
end
