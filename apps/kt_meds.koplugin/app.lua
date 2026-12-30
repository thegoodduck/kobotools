-- Medication Log: Track medicines and doses taken today, with times and a 7-day history
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("meds")
    local meds = st:readSetting("meds") or { { name = "Vitamin D", times = 1 } }
    local log = st:readSetting("log") or {}
    local m
    local build
    local function save() st:saveSetting("meds", meds); st:saveSetting("log", log); st:flush() end
    local function takenToday(name) local n = 0 for _, e in ipairs(log) do if e.d == K.today() and e.n == name then n = n + 1 end end return n end
    build = function()
        local items = {}
        for i, md in ipairs(meds) do
            local n = takenToday(md.name)
            items[#items + 1] = { text = (n >= md.times and "✓ " or "○ ") .. md.name, mandatory = n .. " / " .. md.times .. " today", callback = function()
                K.choose(md.name, { "Take a dose now", "Undo last dose", "Edit", "Delete" }, function(a)
                    if a == 1 then log[#log + 1] = { d = K.today(), t = os.date("%H:%M"), n = md.name }
                    elseif a == 2 then for k = #log, 1, -1 do if log[k].n == md.name and log[k].d == K.today() then table.remove(log, k) break end end
                    elseif a == 3 then K.form("Edit", { { "Name", md.name }, { "Doses per day", md.times, num = true } }, function(v)
                        -- doses are logged by name: carry them over, so a renamed medicine still shows what was taken today
                        if v[1] ~= "" and v[1] ~= md.name then
                            for _, e in ipairs(log) do if e.n == md.name then e.n = v[1] end end
                            md.name = v[1]
                        end
                        md.times = tonumber(v[2]) or 1; save(); build() end) return
                    else table.remove(meds, i) end
                    save(); build()
                end) end }
        end
        items[#items + 1] = { text = "＋ Add medicine", callback = function() K.form("Medicine", { { "Name", "" }, { "Doses per day", 1, num = true } }, function(v)
            if v[1] ~= "" then meds[#meds + 1] = { name = v[1], times = tonumber(v[2]) or 1 }; save(); build() end end) end }
        items[#items + 1] = { text = "History (7 days)", callback = function()
            local t = {}
            for k = #log, 1, -1 do local e = log[k]; if K.dayNum(K.today()) - (K.dayNum(e.d) or 0) < 7 then t[#t + 1] = e.d .. " " .. e.t .. "  " .. e.n end end
            K.viewer("Doses", #t > 0 and table.concat(t, "\n") or "No doses logged", { mono = true }) end }
        while #log > 500 do table.remove(log, 1) end
        if m then K.refill(m, "Medication · " .. K.today(), items) else m = K.menu{ title = "Medication · " .. K.today(), items = items, on_close = on_close } end
    end
    build()
end
