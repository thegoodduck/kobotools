-- Time Tracker: Start/stop timers per project and see where your hours go
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.timelog = function(on_close)
    local K = require("ktkit")
    local st = K.settings("timelog")
    local projects = st:readSetting("projects") or { { name = "Reading", secs = 0 }, { name = "Work", secs = 0 } }
    local running = st:readSetting("running") -- { i = idx, since = time }
    local G
    local alive = true
    local function save() st:saveSetting("projects", projects); st:saveSetting("running", running); st:flush() end
    local function cur(i) local p = projects[i]; return p.secs + ((running and running.i == i) and (os.time() - running.since) or 0) end
    local function hm(s) return string.format("%d:%02d", math.floor(s / 3600), math.floor(s / 60) % 60) end
    local function stop() if running then projects[running.i].secs = cur(running.i); running = nil end end
    local function paint(bb, x, y, w, h)
        local rh = math.min(130, math.floor(h / math.max(1, #projects)))
        local tot = 0 for i = 1, #projects do tot = tot + cur(i) end
        for i, p in ipairs(projects) do
            local yy = y + (i - 1) * rh
            if yy + rh > y + h then break end
            local on = running and running.i == i
            K.rbox(bb, x, yy + 5, w, rh - 10, on and K.C.lgreen or K.WHITE, on and K.C.green or K.GRAY, on and 5 or 2, 14)
            K.drawTextL(bb, (on and "● " or "○ ") .. p.name, 32, x + 20, yy + 20, on and K.C.green or K.BLACK, true)
            K.drawText(bb, hm(cur(i)), 40, x + w - 260, yy + 5, 240, rh - 10, K.BLACK, true)
            K.fill(bb, x + 20, yy + rh - 32, math.floor((w - 300) * (tot > 0 and cur(i) / tot or 0)), 12, K.SEQ[(i - 1) % #K.SEQ + 1])
        end
    end
    local function tap(tx, ty)
        local rh = math.min(130, math.floor(G.bh / math.max(1, #projects)))
        local i = math.floor(ty / rh) + 1
        if not projects[i] then return end
        if running and running.i == i then stop() else stop(); running = { i = i, since = os.time() } end
        save(); G.set(running and ("Timing " .. projects[running.i].name .. " — tap again to stop") or "Stopped"); G.redraw()
    end
    G = K.game{ title = "Time Tracker", color = K.C.green, paint = paint, tap = tap, on_close = on_close, on_exit = function() alive = false end, rows = {
        { { text = "＋ Project", callback = function() K.input("Project name", "", function(t) if t ~= "" then projects[#projects + 1] = { name = t, secs = 0 }; save(); G.redraw() end end) end },
          { text = "Adjust…", callback = function()
            local names = {} for i, p in ipairs(projects) do names[i] = p.name .. " " .. hm(cur(i)) end
            K.choose("Project", names, function(i) K.choose(projects[i].name, { "Add 15 min", "Subtract 15 min", "Reset to 0", "Rename", "Delete" }, function(a)
                stop()
                local p = projects[i]
                if a == 1 then p.secs = p.secs + 900 elseif a == 2 then p.secs = math.max(0, p.secs - 900) elseif a == 3 then p.secs = 0
                elseif a == 4 then K.input("Rename", "", function(t) p.name = t; save(); G.redraw() end, p.name) else table.remove(projects, i) end
                save(); G.redraw() end) end) end },
          { text = "Stop all", callback = function() stop(); save(); G.set("Stopped"); G.redraw() end } } } }
    G.set(running and ("Timing " .. projects[running.i].name) or "Tap a project to start its timer")
    G.show()
    K.every(60, function() G.redraw() end, function() return alive end)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_timelog", is_doc_only = false }
