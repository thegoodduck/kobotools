-- Today: Dashboard of your day: birthdays, bills, plants, routines, exams and plans from your other apps
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.today = function(on_close)
    local K = require("ktkit")
    local function rd(app, key) local ok, v = pcall(function() return K.settings(app):readSetting(key) end) return ok and v or nil end
    local today = K.dayNum(K.today())
    local sections = {}
    local function add(title, col, lines) if #lines > 0 then sections[#sections + 1] = { title, col, lines } end end
    -- birthdays (next 14 days)
    local bl = {}
    for _, r in ipairs(rd("birthdays", "records") or {}) do
        local m, d = tostring(r.date or ""):match("(%d+)-(%d+)$")
        if m then
            local now = os.date("*t")
            for yy = now.year, now.year + 1 do
                local dn = K.dayNum(string.format("%04d-%02d-%02d", yy, tonumber(m), tonumber(d)))
                if dn and dn >= today and dn - today <= 14 then bl[#bl + 1] = (dn == today and "TODAY: " or ("in " .. (dn - today) .. " d: ")) .. (r.name or "?"); break end
            end
        end
    end
    add("Birthdays", K.C.pink, bl)
    -- bills due within 7 days, unpaid this month
    local bills = {}
    for _, r in ipairs(rd("bills", "records") or {}) do
        if r.paid ~= os.date("%Y-%m") then
            local dd = (tonumber(r.day) or 1) - tonumber(os.date("%d"))
            if dd >= 0 and dd <= 7 then bills[#bills + 1] = string.format("%s %s due %s", r.name or "?", K.fmt(r.amount or 0, 2), dd == 0 and "today" or ("in " .. dd .. " d")) end
        end
    end
    add("Bills", K.C.red, bills)
    -- plants to water
    local pl = {}
    for _, r in ipairs(rd("plants", "records") or {}) do
        local last = K.dayNum(r.last or "") or today
        local due = last + (r.every or 7) - today
        if due <= 0 then pl[#pl + 1] = (r.name or "?") .. (due < 0 and (" (" .. -due .. " d overdue)") or "") end
    end
    add("Water today", K.C.green, pl)
    -- routines
    local routines = rd("routines", "routines") or {}
    local done = rd("routines", "done") or {}
    local rl = {}
    for _, r in ipairs(routines) do
        local n = 0
        for i = 1, #(r.steps or {}) do if done[K.today() .. "|" .. r.name .. "|" .. i] then n = n + 1 end end
        rl[#rl + 1] = string.format("%s %s  %d/%d", n == #(r.steps or {}) and "✓" or "○", r.name, n, #(r.steps or {}))
    end
    add("Routines", K.C.teal, rl)
    -- exams
    local ex = {}
    for _, r in ipairs(rd("exams", "records") or {}) do
        local d = (K.dayNum(r.date or "") or 0) - today
        if d >= 0 and d <= 21 then ex[#ex + 1] = string.format("%s in %d days (%d/%d topics)", r.subject or "?", d, r.done or 0, r.topics or 0) end
    end
    add("Exams", K.C.purple, ex)
    -- day planner
    local plans = (rd("dayplanner", "plans") or {})[K.today()] or {}
    local pp = {}
    for h = 0, 23 do local e = plans[tostring(h)]; if e then pp[#pp + 1] = string.format("%02d:00  %s", h, e.t) end end
    add("Today's plan", K.C.blue, pp)
    -- todo-ish: goals
    local gl = {}
    for _, g in ipairs(rd("goals", "goals") or {}) do if (g.done or 0) < (g.target or 0) then gl[#gl + 1] = string.format("%s  %s/%s", g.name, K.fmt(g.done or 0), K.fmt(g.target or 0)) end end
    add("Goals in progress", K.C.orange, gl)
    local G
    local function paint(bb, x, y, w, h)
        K.drawText(bb, os.date("%A"), 56, x, y, w, 70, K.C.navy, true)
        K.drawText(bb, os.date("%d %B %Y") .. "  ·  day " .. os.date("%j") .. "  ·  week " .. os.date("%V"), 28, x, y + 70, w, 40, K.DARK)
        local yy = y + 130
        if #sections == 0 then K.drawWrapped(bb, "Nothing scheduled. This dashboard gathers birthdays, bills, plants, routines, exams, day plans and goals from the other Claude Apps — add some there and they'll show up here.", 30, x + 20, yy + 20, w - 40, K.DARK) return end
        for _, sec in ipairs(sections) do
            if yy > y + h - 80 then break end
            K.rbox(bb, x, yy, w, 44, sec[2], false, 0, 10)
            K.drawTextL(bb, sec[1], 28, x + 14, yy + 6, K.WHITE, true)
            yy = yy + 52
            for i, l in ipairs(sec[3]) do
                if i > 5 or yy > y + h - 40 then break end
                K.drawTextL(bb, l, 28, x + 20, yy, K.BLACK)
                yy = yy + 40
            end
            yy = yy + 10
        end
    end
    G = K.game{ title = "Today", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Refresh", callback = function() G.redraw(true) end } } } }
    G.set(#sections .. " things on your radar"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_today", is_doc_only = false }
