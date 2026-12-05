-- Days Since: Colourful counters for the last time you did something: watered plants, called home, changed filters
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dayssince = function(on_close)
    local K = require("ktkit")
    local st = K.settings("dayssince")
    local items = st:readSetting("items") or { { name = "Watered plants", d = K.today(), goal = 4 }, { name = "Called family", d = K.today(), goal = 7 }, { name = "Changed bedsheets", d = K.today(), goal = 14 } }
    local G
    local function save() st:saveSetting("items", items); st:flush() end
    local function days(it) return K.dayNum(K.today()) - K.dayNum(it.d) end
    local function layout(w, h)
        local n = math.max(1, #items)
        local cols = n <= 4 and 1 or 2
        local rows = math.ceil(n / cols)
        return cols, math.floor(w / cols), math.min(220, math.floor(h / rows))
    end
    local function paint(bb, x, y, w, h)
        if #items == 0 then K.empty(bb, x, y, w, h, "↻", "Nothing tracked yet", "Tap ＋ Add for things you do now and then (watered plants, changed the sheets, called Mum) and see how many days it has been.") return end
        local cols, cw, chh = layout(w, h)
        for i, it in ipairs(items) do
            local cx, cy = x + ((i - 1) % cols) * cw, y + math.floor((i - 1) / cols) * chh
            local dd = days(it)
            local ratio = it.goal > 0 and dd / it.goal or 0
            local c = ratio < 0.75 and K.C.green or (ratio <= 1 and K.C.orange or K.C.red)
            K.rbox(bb, cx + 10, cy + 10, cw - 20, chh - 20, K.WHITE, c, 5, 20)
            K.rrect(bb, cx + 10, cy + 10, math.floor((cw - 20) * 0.32), chh - 20, c, 20)
            K.drawText(bb, tostring(dd), math.min(90, math.floor(chh * 0.45)), cx + 10, cy + 10, math.floor((cw - 20) * 0.32), chh - 60, K.WHITE, true)
            K.drawText(bb, dd == 1 and "day" or "days", 24, cx + 10, cy + chh - 70, math.floor((cw - 20) * 0.32), 40, K.WHITE)
            local tx = cx + 30 + math.floor((cw - 20) * 0.32)
            K.drawWrapped(bb, it.name, cols == 1 and 34 or 26, tx, cy + 26, cw - (tx - cx) - 20, K.BLACK, true)
            local sub = it.goal > 0 and ("every " .. it.goal .. " days · " .. (dd > it.goal and ("overdue by " .. (dd - it.goal)) or ((it.goal - dd) .. " to go"))) or "no goal"
            K.drawTextL(bb, sub, 22, tx, cy + chh - 60, c, true)
        end
    end
    local function tap(tx, ty)
        local cols, cw, chh = layout(G.bw, G.bh)
        local i = math.floor(ty / chh) * cols + math.floor(tx / cw) + 1
        local it = items[i]
        if not it then return end
        K.choose(it.name, { "✓ Did it today (reset)", "Did it on another date…", "Edit", "Delete" }, function(j)
            if j == 1 then it.d = K.today(); save(); G.redraw()
            elseif j == 2 then K.input("Date (YYYY-MM-DD)", "", function(t) if K.dayNum(t) then it.d = t; save(); G.redraw() end end, it.d)
            elseif j == 3 then K.form("Edit", { { "Name", it.name }, { "Goal: every N days (0 = none)", it.goal, num = true } }, function(v) it.name = v[1]; it.goal = tonumber(v[2]) or 0; save(); G.redraw() end)
            else K.confirm("Delete \"" .. it.name .. "\"?", function() table.remove(items, i); save(); G.redraw() end, "Delete") end
        end)
    end
    G = K.game{ title = "Days Since", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Add", callback = function() K.form("New counter", { { "What?", "" }, { "Goal: every N days (0 = none)", 7, num = true } }, function(v)
              if v[1] == "" then return end
              items[#items + 1] = { name = v[1], d = K.today(), goal = tonumber(v[2]) or 0 }; save(); G.redraw()
          end) end },
          { text = "Sort by overdue", callback = function() table.sort(items, function(a, b) return (days(a) - a.goal) > (days(b) - b.goal) end); save(); G.redraw() end } } } }
    G.set("Tap a card to reset it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_dayssince", is_doc_only = false }
