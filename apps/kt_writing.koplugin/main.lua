-- Writing Tracker: Daily word counts toward a writing goal (50,000 in November!), with a par line and streaks
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.writing = function(on_close)
    local K = require("ktkit")
    local st = K.settings("writing")
    local s = st:readSetting("s")
    if not s then
        local t = os.date("*t")
        local last = os.date("*t", os.time{ year = t.year, month = t.month + 1, day = 0, hour = 12 })
        s = { goal = 50000, start = string.format("%04d-%02d-01", t.year, t.month), finish = string.format("%04d-%02d-%02d", t.year, t.month, last.day), words = {}, title = "My novel" }
    end
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function stats()
        local d0, d1 = K.dayNum(s.start), K.dayNum(s.finish)
        local today = K.dayNum(K.today())
        local total, cum = 0, {}
        for d = d0, d1 do total = total + (s.words[K.ymd(d)] or 0); cum[#cum + 1] = total end
        local upto = 0
        for d = d0, math.min(today, d1) do upto = upto + (s.words[K.ymd(d)] or 0) end
        local streak = 0
        local d = today
        if not s.words[K.ymd(d)] then d = d - 1 end
        while s.words[K.ymd(d)] and s.words[K.ymd(d)] > 0 do streak = streak + 1; d = d - 1 end
        return d0, d1, today, total, cum, streak
    end
    local function paint(bb, x, y, w, h)
        local d0, d1, today, total, cum, streak = stats()
        local days = d1 - d0 + 1
        local left = math.max(1, d1 - today + 1)
        K.drawText(bb, s.title, 32, x, y + 4, w, 44, K.C.purple, true)
        K.drawText(bb, string.format("%s / %s words  (%d%%)", K.fmt(total, 0), K.fmt(s.goal, 0), math.floor(total * 100 / s.goal)), 30, x, y + 50, w, 40, K.BLACK, true)
        K.rrect(bb, x + 30, y + 96, w - 60, 24, K.LIGHT, 12)
        K.rrect(bb, x + 30, y + 96, math.max(24, math.floor((w - 60) * math.min(1, total / s.goal))), 24, total >= s.goal and K.C.yellow or K.C.purple, 12)
        local cx, cy, cw, ch = x + 70, y + 140, w - 100, math.floor(h * 0.45)
        K.box(bb, cx, cy, cw, ch, K.WHITE, K.GRAY, 2)
        local function px(i) return cx + (i - 1) / math.max(1, days - 1) * cw end
        local function py(v) return cy + ch - v / s.goal * ch * 0.9 end
        K.line(bb, px(1), py(0), px(days), py(s.goal), 3, K.C.lgreen)
        local shown = math.min(days, today - d0 + 1)
        for i = 2, shown do K.line(bb, px(i - 1), py(cum[i - 1]), px(i), py(cum[i]), 5, K.C.purple) end
        for i = 1, shown do local wds = s.words[K.ymd(d0 + i - 1)] or 0; if wds > 0 then K.circle(bb, px(i), py(cum[i]), 5, K.C.purple) end end
        if today >= d0 and today <= d1 then K.fill(bb, px(today - d0 + 1), cy, 2, ch, K.C.orange) end
        K.drawTextL(bb, os.date("%d %b", d0 * 86400 + 43200), 20, cx, cy + ch + 4, K.DARK)
        local e = os.date("%d %b", d1 * 86400 + 43200)
        K.drawTextL(bb, e, 20, cx + cw - K.textWidth(e, 20), cy + ch + 4, K.DARK)
        local need = math.max(0, s.goal - total)
        local par = math.floor(s.goal * math.min(days, math.max(0, today - d0 + 1)) / days)
        local ty = cy + ch + 40
        local lines = {
            { "Today", K.fmt(s.words[K.today()] or 0, 0) .. " words", K.C.purple },
            { "Par for today", K.fmt(par, 0) .. (total >= par and "  ✓ ahead by " .. K.fmt(total - par, 0) or "  behind by " .. K.fmt(par - total, 0)), total >= par and K.C.green or K.C.red },
            { "Needed per day", today > d1 and "—" or K.fmt(math.ceil(need / left), 0) .. " words for " .. left .. " days", K.BLACK },
            { "Streak", streak .. (streak == 1 and " day" or " days"), K.C.orange },
        }
        for i, l in ipairs(lines) do
            K.drawTextL(bb, l[1], 26, x + 30, ty + (i - 1) * 42, K.DARK)
            K.drawTextL(bb, l[2], 26, x + 300, ty + (i - 1) * 42, l[3], true)
        end
    end
    G = K.game{ title = "Writing Tracker", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "+ Words today", callback = function() K.input("Words written now (adds to today)", "e.g. 1667", function(t) local v = tonumber(t); if v then s.words[K.today()] = math.max(0, (s.words[K.today()] or 0) + math.floor(v)); save(); G.redraw() end end, "", true) end },
          { text = "Set today", callback = function() K.input("Today's total word count", "", function(t) local v = tonumber(t); if v then s.words[K.today()] = math.max(0, math.floor(v)); save(); G.redraw() end end, tostring(s.words[K.today()] or 0), true) end },
          { text = "Project…", callback = function() K.form("Project", { { "Title", s.title }, { "Word goal", s.goal, num = true }, { "Start (YYYY-MM-DD)", s.start }, { "End (YYYY-MM-DD)", s.finish } }, function(v)
              if K.dayNum(v[3]) and K.dayNum(v[4]) and K.dayNum(v[4]) > K.dayNum(v[3]) then s.title = v[1]; s.goal = math.max(1, tonumber(v[2]) or s.goal); s.start = v[3]; s.finish = v[4]; save(); G.redraw(true) else K.info("Please use dates like 2026-11-01.") end
          end) end } } } }
    G.set("Green line = par pace · purple = you"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_writing", is_doc_only = false }
