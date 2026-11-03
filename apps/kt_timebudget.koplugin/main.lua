-- Time Budget: Plan your 168-hour week: sleep, work, family, exercise… as a colour pie with hours left over
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.timebudget = function(on_close)
    local K = require("ktkit")
    local st = K.settings("timebudget")
    local cats = st:readSetting("cats") or { { "Sleep", 56 }, { "Work", 40 }, { "Commute", 5 }, { "Meals & chores", 14 }, { "Family & friends", 14 }, { "Exercise", 4 }, { "Reading", 5 }, { "Screens", 10 } }
    local G
    local function save() st:saveSetting("cats", cats); st:flush() end
    local function paint(bb, x, y, w, h)
        local used = 0
        for _, c in ipairs(cats) do used = used + c[2] end
        local free = 168 - used
        local cx, cy, R = x + w / 2, y + 30 + math.min(w, h) * 0.3, math.floor(math.min(w, h) * 0.28)
        local a0 = -math.pi / 2
        local all = {}
        for i, c in ipairs(cats) do all[#all + 1] = { c[1], c[2], K.SEQ[(i - 1) % #K.SEQ + 1] } end
        if free > 0 then all[#all + 1] = { "Unplanned", free, K.LIGHT } end
        local tot = math.max(168, used)
        for _, c in ipairs(all) do
            local a1 = a0 + c[2] / tot * 2 * math.pi
            local pts = { cx, cy }
            local steps = math.max(2, math.floor((a1 - a0) * 20))
            for k = 0, steps do local a = a0 + (a1 - a0) * k / steps; pts[#pts + 1] = cx + R * math.cos(a); pts[#pts + 1] = cy + R * math.sin(a) end
            if c[2] > 0 then K.poly(bb, pts, c[3]) end
            a0 = a1
        end
        K.circle(bb, cx, cy, R * 0.45, K.WHITE)
        K.drawText(bb, free >= 0 and (K.fmt(free, 1) .. " h") or (K.fmt(-free, 1) .. " h"), 36, cx - R * 0.45, cy - 30, R * 0.9, 44, free >= 0 and K.C.green or K.C.red, true)
        K.drawText(bb, free >= 0 and "free" or "over!", 20, cx - R * 0.45, cy + 14, R * 0.9, 26, K.DARK)
        local ly = cy + R + 20
        local colw = math.floor((w - 40) / 2)
        for i, c in ipairs(all) do
            local lx = x + 20 + ((i - 1) % 2) * colw
            local yy = ly + math.floor((i - 1) / 2) * 40
            K.rrect(bb, lx, yy + 4, 26, 26, c[3], 6)
            K.drawTextL(bb, string.format("%s  %s h (%s/day)", c[1], K.fmt(c[2], 1), K.fmt(c[2] / 7, 1)), 22, lx + 36, yy, K.BLACK)
        end
    end
    G = K.game{ title = "Time Budget", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Edit…", callback = function()
              local o = {} for i, c in ipairs(cats) do o[i] = c[1] .. " — " .. c[2] .. " h" end o[#o + 1] = "＋ New category"
              K.choose("Category", o, function(i)
                  local c = cats[i] or { "", 1 }
                  K.form(cats[i] and "Edit" or "New category", { { "Name (blank to delete)", c[1] }, { "Hours per week", c[2], num = true } }, function(v)
                      if v[1] == "" then if cats[i] then table.remove(cats, i) end else c[1] = v[1]; c[2] = math.max(0, tonumber(v[2]) or 0); if not cats[i] then cats[#cats + 1] = c end end
                      save(); G.redraw(true)
                  end)
              end)
          end } } } }
    G.set("A week has 168 hours — where do yours go?"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_timebudget", is_doc_only = false }
