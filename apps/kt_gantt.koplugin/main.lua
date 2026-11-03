-- Gantt Chart: Plan a project as colour bars on a timeline: tasks, dates, progress and today's line
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gantt = function(on_close)
    local K = require("ktkit")
    local st = K.settings("gantt")
    local tasks = st:readSetting("tasks")
    if not tasks then
        local t0 = K.dayNum(K.today())
        tasks = { { name = "Research", s = K.ymd(t0 - 3), e = K.ymd(t0 + 4), p = 60 }, { name = "Design", s = K.ymd(t0 + 2), e = K.ymd(t0 + 12), p = 10 }, { name = "Build", s = K.ymd(t0 + 10), e = K.ymd(t0 + 25), p = 0 }, { name = "Launch", s = K.ymd(t0 + 26), e = K.ymd(t0 + 28), p = 0 } }
    end
    local G
    local function save() st:saveSetting("tasks", tasks); st:flush() end
    local function range()
        local a, b = math.huge, -math.huge
        for _, t in ipairs(tasks) do a = math.min(a, K.dayNum(t.s) or a); b = math.max(b, K.dayNum(t.e) or b) end
        if a == math.huge then a = K.dayNum(K.today()); b = a + 14 end
        return a - 1, b + 1
    end
    local function geom(w, h) return 220, math.floor(math.min(90, (h - 80) / math.max(1, #tasks))) end
    local function paint(bb, x, y, w, h)
        local a, b = range()
        local lw, rh = geom(w, h)
        local tx0, tw = x + lw, w - lw - 20
        local days = b - a
        local function px(d) return tx0 + (d - a) / days * tw end
        -- week grid
        for d = a, b do
            local wd = tonumber(os.date("%w", d * 86400 + 43200))
            if wd == 1 then
                K.fill(bb, px(d), y + 40, 1, h - 40, K.LIGHT)
                K.drawTextL(bb, os.date("%d %b", d * 86400 + 43200), 18, px(d) + 3, y + 10, K.DARK)
            end
            if wd == 0 or wd == 6 then K.fill(bb, px(d), y + 40, math.ceil(tw / days), h - 40, K.rgb(0xF4, 0xF4, 0xF8)) end
        end
        for i, t in ipairs(tasks) do
            local ty = y + 50 + (i - 1) * rh
            local col = K.SEQ[(i - 1) % #K.SEQ + 1]
            K.drawWrapped(bb, t.name, 24, x + 10, ty + 8, lw - 20, K.BLACK, true)
            local s, e = K.dayNum(t.s), K.dayNum(t.e)
            if s and e then
                local x1, x2 = px(s), px(e + 1)
                K.rrect(bb, x1, ty + 10, math.max(8, x2 - x1), rh - 24, K.LSEQ[(i - 1) % #K.LSEQ + 1] or K.LIGHT, 10)
                K.rrect(bb, x1, ty + 10, math.max(8, (x2 - x1) * (t.p or 0) / 100), rh - 24, col, 10)
                K.drawTextL(bb, (t.p or 0) .. "%", 18, x1 + 6, ty + rh - 36, K.BLACK, true)
            end
        end
        local today = K.dayNum(K.today())
        if today >= a and today <= b then K.fill(bb, px(today) - 1, y + 36, 3, h - 36, K.C.red); K.drawTextL(bb, "today", 18, px(today) + 4, y + h - 26, K.C.red, true) end
    end
    local function editTask(i)
        local t = tasks[i] or { name = "", s = K.today(), e = K.ymd(K.dayNum(K.today()) + 7), p = 0 }
        K.form(i and "Edit task" or "New task", { { "Task", t.name }, { "Start (YYYY-MM-DD)", t.s }, { "End (YYYY-MM-DD)", t.e }, { "Progress %", t.p, num = true } }, function(v)
            if not K.dayNum(v[2]) or not K.dayNum(v[3]) then K.info("Dates must look like 2026-11-15.") return end
            local n = { name = v[1] ~= "" and v[1] or "Task", s = v[2], e = v[3], p = K.clamp(tonumber(v[4]) or 0, 0, 100) }
            if K.dayNum(n.e) < K.dayNum(n.s) then n.s, n.e = n.e, n.s end
            if i then tasks[i] = n else tasks[#tasks + 1] = n end
            save(); G.redraw(true)
        end)
    end
    local function tap(tx, ty)
        local lw, rh = geom(G.bw, G.bh)
        local i = math.floor((ty - 50) / rh) + 1
        if not tasks[i] then return end
        K.choose(tasks[i].name, { "Edit", "Progress +25%", "Mark done", "Move up", "Delete" }, function(j)
            local t = tasks[i]
            if j == 1 then editTask(i) return
            elseif j == 2 then t.p = math.min(100, (t.p or 0) + 25)
            elseif j == 3 then t.p = 100
            elseif j == 4 and i > 1 then tasks[i], tasks[i - 1] = tasks[i - 1], tasks[i]
            elseif j == 5 then table.remove(tasks, i) end
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Gantt Chart", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Task", callback = function() editTask(nil) end },
          { text = "Summary", callback = function()
              local done, tot = 0, 0
              local lines = {}
              for _, t in ipairs(tasks) do tot = tot + 1; if (t.p or 0) >= 100 then done = done + 1 end lines[#lines + 1] = string.format("%s  %s → %s  %d%%", t.name, t.s, t.e, t.p or 0) end
              local a, b = range()
              K.viewer("Project summary", string.format("%d of %d tasks done. Project spans %d days.\n\n", done, tot, b - a - 1) .. table.concat(lines, "\n"))
          end } } } }
    G.set("Tap a task to edit or update progress"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gantt", is_doc_only = false }
