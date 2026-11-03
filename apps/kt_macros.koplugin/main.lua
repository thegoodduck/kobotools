-- Macro Tracker: Log meals by protein, carbs and fat; colour rings show today's calories and macros against goals
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.macros = function(on_close)
    local K = require("ktkit")
    local st = K.settings("macros")
    local s = st:readSetting("s") or { goal = { kcal = 2000, p = 120, c = 220, f = 70 }, log = {} }
    local day = K.today()
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function totals(d)
        local t = { kcal = 0, p = 0, c = 0, f = 0 }
        for _, e in ipairs(s.log[d] or {}) do t.p = t.p + e.p; t.c = t.c + e.c; t.f = t.f + e.f end
        t.kcal = t.p * 4 + t.c * 4 + t.f * 9
        return t
    end
    local function ring(bb, cx, cy, r, frac, col, label, val, goal)
        K.circle(bb, cx, cy, r, K.rgb(0xE8, 0xE8, 0xEE))
        local steps = math.floor(math.min(1, frac) * 72)
        if frac <= 0 then steps = -1 end
    for k = 0, steps do local a = -math.pi / 2 + k / 72 * 2 * math.pi; K.circle(bb, cx + math.cos(a) * r * 0.84, cy + math.sin(a) * r * 0.84, r * 0.16, frac > 1.05 and K.C.red or col) end
        K.circle(bb, cx, cy, r * 0.66, K.WHITE)
        K.drawText(bb, val, math.floor(r * 0.36), cx - r, cy - r * 0.32, 2 * r, r * 0.45, K.BLACK, true)
        K.drawText(bb, "/ " .. goal, math.floor(r * 0.2), cx - r, cy + r * 0.1, 2 * r, r * 0.3, K.DARK)
        K.drawText(bb, label, 24, cx - r, cy + r + 4, 2 * r, 30, col, true)
    end
    local function paint(bb, x, y, w, h)
        local t = totals(day)
        local g = s.goal
        K.drawText(bb, day == K.today() and "Today" or day, 30, x, y + 4, w, 40, K.C.navy, true)
        ring(bb, x + w / 2, y + 170, 120, t.kcal / g.kcal, K.C.orange, "Calories", K.fmt(t.kcal, 0), g.kcal)
        local r = 80
        ring(bb, x + w / 6, y + 420, r, t.p / g.p, K.C.red, "Protein g", K.fmt(t.p, 0), g.p)
        ring(bb, x + w / 2, y + 420, r, t.c / g.c, K.C.blue, "Carbs g", K.fmt(t.c, 0), g.c)
        ring(bb, x + 5 * w / 6, y + 420, r, t.f / g.f, K.C.yellow, "Fat g", K.fmt(t.f, 0), g.f)
        local ty = y + 560
        for k, e in ipairs(s.log[day] or {}) do
            local yy = ty + (k - 1) * 40
            if yy > y + h - 40 then break end
            K.drawTextL(bb, e.name, 24, x + 30, yy, K.BLACK, true)
            local d = string.format("P%s C%s F%s · %s kcal", K.fmt(e.p, 0), K.fmt(e.c, 0), K.fmt(e.f, 0), K.fmt(e.p * 4 + e.c * 4 + e.f * 9, 0))
            K.drawTextL(bb, d, 22, x + w - 30 - K.textWidth(d, 22), yy, K.DARK)
        end
    end
    G = K.game{ title = "Macro Tracker", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "＋ Food", callback = function() K.form("Add food", { { "Name", "" }, { "Protein (g)", "", num = true }, { "Carbs (g)", "", num = true }, { "Fat (g)", "", num = true } }, function(v)
              s.log[day] = s.log[day] or {}
              table.insert(s.log[day], { name = v[1] ~= "" and v[1] or "Food", p = tonumber(v[2]) or 0, c = tonumber(v[3]) or 0, f = tonumber(v[4]) or 0 })
              save(); G.redraw()
          end) end },
          { text = "Undo", callback = function() if s.log[day] and #s.log[day] > 0 then table.remove(s.log[day]); save(); G.redraw() end end },
          { text = "◀ Day", callback = function() day = K.ymd(K.dayNum(day) - 1); G.redraw() end }, { text = "Day ▶", callback = function() day = K.ymd(K.dayNum(day) + 1); G.redraw() end } },
        { { text = "Goals…", callback = function() K.form("Daily goals", { { "Calories", s.goal.kcal, num = true }, { "Protein g", s.goal.p, num = true }, { "Carbs g", s.goal.c, num = true }, { "Fat g", s.goal.f, num = true } }, function(v)
              s.goal = { kcal = tonumber(v[1]) or 2000, p = tonumber(v[2]) or 120, c = tonumber(v[3]) or 220, f = tonumber(v[4]) or 70 }; save(); G.redraw(true)
          end) end },
          { text = "Week", callback = function()
              local t = {}
              for k = 6, 0, -1 do local d = K.ymd(K.dayNum(K.today()) - k); local tt = totals(d); t[#t + 1] = string.format("%s  %5s kcal  P%3s C%3s F%3s", d, K.fmt(tt.kcal, 0), K.fmt(tt.p, 0), K.fmt(tt.c, 0), K.fmt(tt.f, 0)) end
              K.viewer("Last 7 days", table.concat(t, "\n"), { mono = true })
          end } } } }
    G.set("Calories are computed from macros (4/4/9 kcal per gram)"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_macros", is_doc_only = false }
