-- Routines: Morning and evening routine checklists that reset every day, with streaks
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("routines")
    local routines = st:readSetting("routines") or {
        { name = "Morning", steps = { "Drink water", "Stretch 5 min", "Make bed", "Plan the day" } },
        { name = "Evening", steps = { "Tidy 10 min", "Prepare tomorrow", "Read 20 pages", "Screens off" } } }
    local done = st:readSetting("done") or {}
    -- repair a damaged file, keeping every routine, step and tick that is still readable
    if type(routines) ~= "table" then routines = {} end
    if type(done) ~= "table" then done = {} end
    for i = #routines, 1, -1 do
        local r = routines[i]
        if type(r) ~= "table" then table.remove(routines, i)
        else
            if type(r.name) ~= "string" then r.name = "Routine " .. i end
            -- an unreadable step keeps its place, so today's ticks still match their steps
            local steps = {}
            for j, x in ipairs(type(r.steps) == "table" and r.steps or {}) do steps[j] = type(x) == "string" and x or "(step)" end
            r.steps = steps
        end
    end
    for k, v in pairs(done) do if type(k) ~= "string" or v ~= true then done[k] = nil end end
    local m
    local top
    local function save() st:saveSetting("routines", routines); st:saveSetting("done", done); st:flush() end
    local function key(r, i) return K.today() .. "|" .. r.name .. "|" .. i end
    local function complete(r) for i = 1, #r.steps do if not done[key(r, i)] then return false end end return #r.steps > 0 end
    local function openR(r)
        local items = {}
        local n = 0
        for i, s in ipairs(r.steps) do
            if done[key(r, i)] then n = n + 1 end
            items[#items + 1] = { text = (done[key(r, i)] and "☑ " or "☐ ") .. s, callback = function() done[key(r, i)] = not done[key(r, i)] or nil; save(); openR(r) end }
        end
        items[#items + 1] = { text = "Edit steps", callback = function() K.input("Steps, one per line", "", function(t)
            r.steps = {} for l in t:gmatch("[^\n]+") do r.steps[#r.steps + 1] = l end save(); openR(r) end, table.concat(r.steps, "\n"), false, true) end }
        items[#items + 1] = { text = "⬆ All routines", callback = top }
        K.refill(m, r.name .. " — " .. n .. "/" .. #r.steps .. (complete(r) and "  ✓ done!" or ""), items)
    end
    top = function()
        -- forget ticks older than 40 days
        local cut = K.dayNum(K.today()) - 40
        for k in pairs(done) do if (K.dayNum(k:sub(1, 10)) or 0) < cut then done[k] = nil end end
        local items = {}
        for i, r in ipairs(routines) do
            local streak, d = 0, K.dayNum(K.today()) - 1
            local function doneOn(day) for s = 1, #r.steps do if not done[K.ymd(day) .. "|" .. r.name .. "|" .. s] then return false end end return #r.steps > 0 end
            if complete(r) then streak = 1 end
            while doneOn(d) do streak = streak + 1; d = d - 1 end
            items[#items + 1] = { text = (complete(r) and "✓ " or "○ ") .. r.name, mandatory = "streak " .. streak, callback = function() openR(r) end,
                hold_callback = function() K.confirm("Delete routine " .. r.name .. "?", function() table.remove(routines, i); save(); top() end) end }
        end
        items[#items + 1] = { text = "＋ New routine", callback = function() K.input("Routine name", "", function(t) if t ~= "" then routines[#routines + 1] = { name = t, steps = {} }; save(); top() end end) end }
        if m then K.refill(m, "Routines · " .. K.today(), items) else m = K.menu{ title = "Routines · " .. K.today(), items = items, on_close = on_close } end
    end
    top()
end
