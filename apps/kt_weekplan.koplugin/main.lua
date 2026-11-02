-- Week Planner: Colour week grid: plan morning, afternoon and evening for 7 days
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.weekplan = function(on_close)
    local K = require("ktkit")
    local st = K.settings("weekplan")
    local plan = st:readSetting("plan") or {}
    local DAYS = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
    local SLOTS = { "Morning", "Afternoon", "Evening" }
    local CAT = { { "Work", K.C.lblue }, { "Home", K.C.lgreen }, { "Social", K.C.lpink }, { "Health", K.C.lorange }, { "Learn", K.C.lpurple }, { "Other", K.C.lyellow } }
    local G
    local function key(d, s) return d .. "_" .. s end
    local function paint(bb, x, y, w, h)
        local lw = 150
        local cw = math.floor((w - lw) / 3)
        local rh = math.floor((h - 50) / 7)
        local today = (tonumber(os.date("%w")) + 6) % 7 + 1
        for s = 1, 3 do K.drawText(bb, SLOTS[s], 28, x + lw + (s - 1) * cw, y, cw, 50, K.BLACK, true) end
        for d = 1, 7 do
            local yy = y + 50 + (d - 1) * rh
            K.fill(bb, x, yy + 2, lw - 6, rh - 4, d == today and K.C.red or K.C.navy)
            K.drawText(bb, DAYS[d], 32, x, yy, lw - 6, rh, K.WHITE, true)
            for s = 1, 3 do
                local e = plan[key(d, s)]
                local cx = x + lw + (s - 1) * cw
                K.rbox(bb, cx + 3, yy + 3, cw - 6, rh - 6, e and CAT[e.cat][2] or K.WHITE, K.GRAY, 2, 10)
                if e then
                    K.drawWrapped(bb, e.text, 24, cx + 12, yy + 10, cw - 24, K.BLACK, false)
                end
            end
        end
    end
    local function tap(tx, ty)
        local lw = 150
        local cw = math.floor((G.bw - lw) / 3)
        local rh = math.floor((G.bh - 50) / 7)
        local d, s = math.floor((ty - 50) / rh) + 1, math.floor((tx - lw) / cw) + 1
        if d < 1 or d > 7 or s < 1 or s > 3 then return end
        local e = plan[key(d, s)]
        K.input(DAYS[d] .. " " .. SLOTS[s], "plan (empty = clear)", function(t)
            if t == "" then plan[key(d, s)] = nil; st:saveSetting("plan", plan); st:flush(); G.redraw(); return end
            local names = {} for i, c in ipairs(CAT) do names[i] = c[1] end
            K.choose("Category", names, function(ci) plan[key(d, s)] = { text = t, cat = ci }; st:saveSetting("plan", plan); st:flush(); G.redraw() end)
        end, e and e.text or "")
    end
    G = K.game{ title = "Week Planner", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Clear week", callback = function() K.confirm("Clear the whole week?", function() plan = {}; st:saveSetting("plan", plan); st:flush(); G.redraw(true) end) end } } } }
    G.set("Tap a slot to plan it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_weekplan", is_doc_only = false }
