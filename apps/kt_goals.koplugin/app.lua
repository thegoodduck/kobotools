-- Goals: Track goals with colour progress bars, steps and deadlines

-- ENGINE START
-- deadline text from day numbers (a past deadline used to read "-3 days left")
local function dueText(due, today)
    if not due or not today then return nil end
    local d = due - today
    if d < 0 then return (-d) .. (d == -1 and " day" or " days") .. " overdue" end
    if d == 0 then return "due today" end
    return d .. (d == 1 and " day left" or " days left")
end
-- rows on the board: n goals in a board h px high. Rows are at most 150 px and never under MIN_ROW (140), so
-- the text and bar keep their size; when they don't all fit, a pager strip takes the bottom of the board
-- and the goals go on pages (they used to shrink to ~65 px for 15 goals, and those past the board could
-- not be reached). -> per page, row height, pages, pager strip height (0 = none)
local MIN_ROW, PAGER = 140, 100
local function pageLayout(n, h)
    if n <= 0 then return 1, 150, 1, 0 end
    if n * MIN_ROW <= h then return n, math.min(150, math.floor(h / n)), 1, 0 end
    local per = math.max(1, math.floor((h - PAGER) / MIN_ROW))
    return per, math.min(150, math.floor((h - PAGER) / per)), math.ceil(n / per), PAGER
end
local function pageOf(i, per) return math.floor((math.max(1, i) - 1) / per) + 1 end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    local st = K.settings("goals")
    local goals = st:readSetting("goals") or {}
    local G
    local sel = 1
    local function save() st:saveSetting("goals", goals); st:flush() end
    local function status() G.set(#goals == 0 and "Add a goal to start" or (#goals .. " goals — tap a goal to select, +/− to update")) end
    local page = 1
    local function layout() return pageLayout(#goals, G.bh) end
    local function showSel() -- the page that holds the selected goal
        local per, _, pages = layout()
        page = math.min(pageOf(sel, per), pages)
    end
    local function paint(bb, x, y, w, h)
        if #goals == 0 then K.drawText(bb, "No goals yet. Tap ＋ New.", 36, x, y, w, 200, K.GRAY) return end
        local per, rh, pages, ph = pageLayout(#goals, h)
        page = math.max(1, math.min(page, pages))
        for slot = 1, per do
            local i = (page - 1) * per + slot
            local g = goals[i]
            if not g then break end
            local yy = y + (slot - 1) * rh
            local pct = g.target > 0 and math.min(1, g.done / g.target) or 0
            local col = K.SEQ[(i - 1) % #K.SEQ + 1]
            K.rbox(bb, x, yy + 6, w, rh - 12, i == sel and K.C.lyellow or K.WHITE, i == sel and K.C.orange or K.GRAY, i == sel and 5 or 2, 16)
            K.drawTextL(bb, g.name, 32, x + 20, yy + 16, K.BLACK, true)
            local info = string.format("%s / %s %s", K.fmt(g.done), K.fmt(g.target), g.unit or "")
            if g.due and g.due ~= "" then
                local d = K.dayNum(g.due)
                if d then info = info .. "  ·  " .. (g.done >= g.target and g.target > 0 and "done" or dueText(d, K.dayNum(K.today()))) end
            end
            K.drawTextL(bb, info, 24, x + 20, yy + 58, K.DARK)
            K.fill(bb, x + 20, yy + rh - 46, w - 40, 26, K.GRAY_E)
            K.fill(bb, x + 20, yy + rh - 46, math.floor((w - 40) * pct), 26, pct >= 1 and K.C.green or col)
            K.drawText(bb, math.floor(pct * 100) .. "%", 24, x + w - 140, yy + 10, 120, 40, col, true)
        end
        if ph > 0 then -- pager strip: ◀ previous | page p / P | next ▶ (also a swipe)
            local py, bw = y + h - ph + 10, math.floor(w / 3)
            local prev, nxt = page > 1, page < pages
            K.rbox(bb, x, py, bw - 10, ph - 20, prev and K.C.lgreen or K.WHITE, prev and K.C.green or K.LIGHT, 3, 16)
            K.drawText(bb, "◀ Prev", 30, x, py, bw - 10, ph - 20, prev and K.BLACK or K.LIGHT, true)
            K.drawText(bb, "Page " .. page .. " / " .. pages, 30, x + bw, py, w - 2 * bw, ph - 20, K.DARK, true)
            K.rbox(bb, x + w - bw + 10, py, bw - 10, ph - 20, nxt and K.C.lgreen or K.WHITE, nxt and K.C.green or K.LIGHT, 3, 16)
            K.drawText(bb, "Next ▶", 30, x + w - bw + 10, py, bw - 10, ph - 20, nxt and K.BLACK or K.LIGHT, true)
        end
    end
    local function turn(dp)
        local _, _, pages = layout()
        local np = math.max(1, math.min(pages, page + dp))
        if np ~= page then page = np; G.redraw() end
    end
    local function tap(tx, ty)
        if #goals == 0 then return end
        local per, rh, _, ph = layout()
        if ph > 0 and ty >= G.bh - ph then
            if tx < G.bw / 2 then turn(-1) else turn(1) end
            return
        end
        local slot = math.floor(ty / rh) + 1
        local i = (page - 1) * per + slot
        if slot <= per and goals[i] then sel = i; G.redraw() end
    end
    local function edit(g)
        K.form(g and "Edit goal" or "New goal", { { "Goal", g and g.name or "" }, { "Target amount", g and g.target or 10, num = true }, { "Unit (e.g. books, km)", g and g.unit or "" },
            { "Deadline YYYY-MM-DD (optional)", g and g.due or "" } }, function(v)
            local t = g or { done = 0 }
            t.name, t.target, t.unit, t.due = v[1] ~= "" and v[1] or "Goal", tonumber(v[2]) or 10, v[3], v[4]
            if not g then goals[#goals + 1] = t; sel = #goals; showSel() end
            save(); status(); G.redraw()
        end)
    end
    G = K.game{ title = "Goals", color = K.C.green, paint = paint, tap = tap, on_close = on_close,
        on_swipe = function(dir) if dir == "west" then turn(1) elseif dir == "east" then turn(-1) end end, rows = {
        { { text = "−1", callback = function() local g = goals[sel]; if g then g.done = math.max(0, g.done - 1); save(); G.redraw() end end },
          { text = "+1", bg = K.C.lgreen, callback = function() local g = goals[sel]; if g then g.done = g.done + 1; save(); G.redraw() end end },
          { text = "Set…", callback = function() local g = goals[sel]; if g then K.input("Progress", "", function(t) g.done = tonumber(t) or g.done; save(); G.redraw() end, tostring(g.done), true) end end } },
        { { text = "＋ New", callback = function() edit(nil) end },
          { text = "Edit", callback = function() if goals[sel] then edit(goals[sel]) end end },
          { text = "Delete", callback = function() if goals[sel] then K.confirm("Delete goal " .. goals[sel].name .. "?", function() table.remove(goals, sel); sel = math.max(1, math.min(sel, #goals)); showSel(); save(); status(); G.redraw() end) end end } } } }
    status(); G.show()
end
