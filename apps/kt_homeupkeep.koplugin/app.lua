-- Home Upkeep: Home maintenance schedule: filters, smoke alarms, gutters — what's due and when
return function(on_close)
    local K = require("ktkit")
    local function due(r) return (K.dayNum(r.last) or K.dayNum(K.today())) + math.floor((r.months or 6) * 30.4) - K.dayNum(K.today()) end
    -- repair a damaged task list before the list reads it, keeping every task that is still readable
    do
        local st = K.settings("homeupkeep")
        local recs = st:readSetting("records")
        if recs ~= nil then
            local fixed, dirty = {}, type(recs) ~= "table"
            for _, r in ipairs(type(recs) == "table" and recs or {}) do
                if type(r) == "table" then
                    if type(r.task) ~= "string" then r.task = "(untitled task)"; dirty = true end
                    if type(r.months) ~= "number" then r.months = 6; dirty = true end
                    if r.last ~= nil and type(r.last) ~= "string" then r.last = nil; dirty = true end
                    if type(r.note) ~= "string" then r.note = ""; dirty = true end
                    fixed[#fixed + 1] = r
                else dirty = true end
            end
            if dirty then st:saveSetting("records", fixed); st:flush() end
        end
    end
    K.records{ app = "homeupkeep", title = "Home Upkeep", noun = "task", on_close = on_close,
        fields = { { key = "task", label = "Task", hint = "e.g. Replace furnace filter" }, { key = "months", label = "Every N months", num = true, default = 6 },
            { key = "last", label = "Last done (YYYY-MM-DD)", default = K.today }, { key = "note", label = "Notes (parts, sizes…)", default = "" } },
        text = function(r) local d = due(r); return (d < 0 and "⚠ " or (d <= 14 and "● " or "")) .. r.task end,
        mandatory = function(r) local d = due(r); return d < 0 and ((-d) .. " d overdue") or ("in " .. d .. " d") end,
        sort = function(a, b) return due(a) < due(b) end,
        summary = function(recs) local n = 0 for _, r in ipairs(recs) do if due(r) <= 14 then n = n + 1 end end return n .. " task(s) due in the next two weeks" end,
        top = { { text = "＋ Add common tasks", fn = function(recs, save, build)
            for _, t in ipairs({ { "Replace furnace / AC filter", 3 }, { "Test smoke & CO alarms", 6 }, { "Clean gutters", 12 }, { "Descale kettle", 2 }, { "Clean fridge coils", 12 }, { "Check fire extinguisher", 12 }, { "Flush water heater", 12 } }) do
                recs[#recs + 1] = { task = t[1], months = t[2], last = K.today(), note = "" }
            end
            save(); build() end } },
        actions = { { text = "Done today", fn = function(r) r.last = K.today() end } },
    }
end
