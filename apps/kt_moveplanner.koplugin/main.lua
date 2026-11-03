-- Move Planner: Moving house? A week-by-week checklist counting down to moving day, with colour progress
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.moveplanner = function(on_close)
    local K = require("ktkit")
    local st = K.settings("moveplanner")
    local s = st:readSetting("s")
    local TASKS = {
        { 8, "Set a moving budget" }, { 8, "Get quotes from removal companies" }, { 8, "Start decluttering room by room" }, { 6, "Book the movers or a van" }, { 6, "Order boxes, tape and markers" },
        { 6, "Tell your landlord / sort the sale" }, { 4, "Start packing rarely used things" }, { 4, "Update address: bank, employer, doctor" }, { 4, "Arrange school or nursery transfer" },
        { 3, "Book internet installation at the new place" }, { 3, "Arrange mail forwarding" }, { 2, "Notify utilities: final readings and new accounts" }, { 2, "Use up frozen food" },
        { 2, "Plan pets and plants for moving day" }, { 1, "Pack an 'open first' box: kettle, chargers, sheets" }, { 1, "Confirm movers and parking" }, { 1, "Defrost the freezer" },
        { 0, "Take meter readings and photos" }, { 0, "Final walk-through, hand over keys" }, { -1, "Unpack the essentials; change the locks" }, { -2, "Register to vote at the new address" },
    }
    if not s then s = { day = K.ymd(K.dayNum(K.today()) + 63), done = {} } end
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local page = 1
    local PER = 9
    local function paint(bb, x, y, w, h)
        local left = K.dayNum(s.day) - K.dayNum(K.today())
        local done = 0
        for i = 1, #TASKS do if s.done[i] then done = done + 1 end end
        K.drawText(bb, left > 0 and (left .. " days to moving day") or (left == 0 and "Moving day is today!" or "Moved " .. (-left) .. " days ago"), 34, x, y + 4, w, 46, K.C.orange, true)
        K.drawText(bb, os.date("%A %d %B %Y", K.dayNum(s.day) * 86400 + 43200) .. " · " .. done .. "/" .. #TASKS .. " done", 24, x, y + 50, w, 32, K.DARK)
        K.rrect(bb, x + 30, y + 88, w - 60, 20, K.LIGHT, 10)
        K.rrect(bb, x + 30, y + 88, math.max(20, math.floor((w - 60) * done / #TASKS)), 20, K.C.green, 10)
        local rh = math.floor((h - 170) / PER)
        page = math.min(page, math.ceil(#TASKS / PER))
        for k = 1, PER do
            local i = (page - 1) * PER + k
            local t = TASKS[i]
            if not t then break end
            local ry = y + 120 + (k - 1) * rh
            local due = K.dayNum(s.day) - t[1] * 7
            local overdue = not s.done[i] and due < K.dayNum(K.today())
            local c = s.done[i] and K.C.green or (overdue and K.C.red or (due - K.dayNum(K.today()) < 8 and K.C.orange or K.C.blue))
            K.rbox(bb, x + 14, ry + 4, w - 28, rh - 8, s.done[i] and K.C.lgreen or K.WHITE, c, 3, 12)
            K.rbox(bb, x + 28, ry + rh / 2 - 18, 36, 36, s.done[i] and K.C.green or K.WHITE, c, 3, 8)
            if s.done[i] then K.drawText(bb, "✓", 28, x + 28, ry + rh / 2 - 18, 36, 36, K.WHITE, true) end
            K.drawTextL(bb, t[2], 24, x + 80, ry + 12, K.BLACK, not s.done[i])
            local when = t[1] > 0 and (t[1] .. " week" .. (t[1] > 1 and "s" or "") .. " before") or (t[1] == 0 and "moving day" or ((-t[1]) .. " week" .. (t[1] < -1 and "s" or "") .. " after"))
            K.drawTextL(bb, when .. " · " .. os.date("%d %b", due * 86400 + 43200), 18, x + 80, ry + rh - 34, c)
        end
    end
    local function tap(tx, ty)
        local rh = math.floor((G.bh - 170) / PER)
        local k = math.floor((ty - 120) / rh) + 1
        local i = (page - 1) * PER + k
        if k >= 1 and k <= PER and TASKS[i] then s.done[i] = not s.done[i] or nil; save(); G.redraw() end
    end
    G = K.game{ title = "Move Planner", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Moving day…", callback = function() K.input("Moving day (YYYY-MM-DD)", "", function(t) if K.dayNum(t) then s.day = t; save(); G.redraw(true) end end, s.day) end },
          { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() page = page + 1; G.redraw() end } } } }
    G.set("Tap a task to tick it off"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_moveplanner", is_doc_only = false }
