-- Project Timeline: Gantt-style timeline: tasks as colour bars across weeks, with progress
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.timeline = function(on_close)
    local K = require("ktkit")
    local st = K.settings("timeline")
    local tasks = st:readSetting("tasks") or {
        { name = "Plan", s = K.today(), e = K.ymd(K.dayNum(K.today()) + 6), p = 50 },
        { name = "Build", s = K.ymd(K.dayNum(K.today()) + 5), e = K.ymd(K.dayNum(K.today()) + 20), p = 0 },
        { name = "Launch", s = K.ymd(K.dayNum(K.today()) + 21), e = K.ymd(K.dayNum(K.today()) + 24), p = 0 } }
    local G
    local function save() st:saveSetting("tasks", tasks); st:flush() end
    local function range()
        local a, b = math.huge, -math.huge
        for _, t in ipairs(tasks) do a = math.min(a, K.dayNum(t.s) or a); b = math.max(b, K.dayNum(t.e) or b) end
        if a == math.huge then a = K.dayNum(K.today()); b = a + 14 end
        return a - 1, b + 1
    end
    local function paint(bb, x, y, w, h)
        local a, b = range()
        local lw = 230
        local dw = (w - lw) / math.max(1, b - a + 1)
        local rh = math.min(90, math.floor((h - 60) / math.max(1, #tasks)))
        for d = a, b do
            if (d - a) % 7 == 0 then K.fill(bb, x + lw + (d - a) * dw, y + 40, 1, #tasks * rh, K.LIGHT); K.drawText(bb, K.ymd(d):sub(6), 18, x + lw + (d - a) * dw - 30, y, 60, 30, K.DARK) end
        end
        local td = K.dayNum(K.today())
        if td >= a and td <= b then K.fill(bb, x + lw + (td - a) * dw, y + 34, 4, #tasks * rh + 12, K.C.red) end
        for i, t in ipairs(tasks) do
            local yy = y + 40 + (i - 1) * rh
            K.drawTextL(bb, t.name, 26, x, yy + rh / 2 - 16, K.BLACK, true)
            local s, e = K.dayNum(t.s) or td, K.dayNum(t.e) or td
            local bx, bw = x + lw + (s - a) * dw, math.max(dw, (e - s + 1) * dw)
            K.rbox(bb, bx, yy + 10, bw, rh - 20, K.LSEQ[(i - 1) % #K.LSEQ + 1], K.SEQ[(i - 1) % #K.SEQ + 1], 2, 10)
            K.rrect(bb, bx + 2, yy + 12, math.max(0, (bw - 4) * (t.p or 0) / 100), rh - 24, K.SEQ[(i - 1) % #K.SEQ + 1], 8)
            K.drawText(bb, (t.p or 0) .. "%", 20, bx, yy + 10, bw, rh - 20, K.BLACK, true)
        end
    end
    local function edit(t)
        K.form(t and "Edit task" or "New task", { { "Task", t and t.name or "" }, { "Start YYYY-MM-DD", t and t.s or K.today() }, { "End YYYY-MM-DD", t and t.e or K.ymd(K.dayNum(K.today()) + 7) }, { "Progress %", t and t.p or 0, num = true } }, function(v)
            local n = t or {}
            n.name, n.s, n.e, n.p = v[1] ~= "" and v[1] or "Task", v[2], v[3], K.clamp(tonumber(v[4]) or 0, 0, 100)
            if not t then tasks[#tasks + 1] = n end
            table.sort(tasks, function(p, q) return (p.s or "") < (q.s or "") end)
            save(); G.redraw(true)
        end)
    end
    G = K.game{ title = "Project Timeline", color = K.C.teal, paint = paint, on_close = on_close,
        tap = function(_, ty)
            local rh = math.min(90, math.floor((G.bh - 60) / math.max(1, #tasks)))
            local t = tasks[math.floor((ty - 40) / rh) + 1]
            if t then K.choose(t.name, { "Edit", "+10% progress", "Delete" }, function(i)
                if i == 1 then edit(t) elseif i == 2 then t.p = math.min(100, (t.p or 0) + 10); save(); G.redraw() else for k, x in ipairs(tasks) do if x == t then table.remove(tasks, k) end end save(); G.redraw(true) end
            end) end
        end,
        rows = { { { text = "＋ Task", callback = function() edit(nil) end }, { text = "Clear all", callback = function() K.confirm("Delete all tasks?", function() tasks = {}; save(); G.redraw(true) end) end } } } }
    G.set("Red line = today · tap a task to edit"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_timeline", is_doc_only = false }
