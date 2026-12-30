-- Scripted UI test (ktmock): every page, sorting and process details, the Storage measurement,
-- pause and the interval button.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
-- ui.tapBoard picks the biggest gesture widget, which here is the whole screen (it takes the page
-- swipes); so find the page board (the one with a tap handler) and tap it directly
local function board()
    local seen = {}
    local function walk(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 40 then return nil end
        seen[w] = true
        local g = rawget(w, "ges_events")
        if g and g.TapBoard and w.dimen and (w.dimen.h or 0) > 400 then return w end
        for _, c in ipairs(w) do local r = walk(c, depth + 1) if r then return r end end
        for _, k in ipairs({ "board", "frame", "vg", "layout", "container", "inner" }) do
            local r = walk(rawget(w, k), depth + 1) if r then return r end
        end
    end
    return walk(ui.shown[1], 0)
end
local function tap(fx, fy)
    ui.paint()
    local b = board()
    ui.check(b ~= nil, "page board found")
    if not b then return end
    local d = b.dimen
    b:onTapBoard(nil, { ges = "tap", pos = { x = d.x + math.floor(d.w * fx), y = d.y + math.floor(d.h * fy) } })
    ui.timers(1)
end
for _, b in ipairs({ "Overview", "Processes", "History", "Storage", "Launches", "Pause", "Every 2 s" }) do ui.check(has(b), "button " .. b) end
ui.timers(4) -- a few samples: CPU shares and the session series need two
ui.press("Processes")
-- the details of row i (rows are 66 px from 124 px down the board), closed again
local function details(i)
    local b = board()
    tap(0.30, (124 + 33 + (i - 1) * 66) / b.dimen.h)
    local t = ui.shown[2] and ui.shown[2].text
    if ui.shown[2] then require("ui/uimanager"):close(ui.shown[2]) end
    return t or ""
end
local function ramPct(t) return tonumber(t:match("%(([%d%.]+)%% of RAM%)")) or -1 end
local function cpuNow(t) return tonumber(t:match("CPU now ([%d%.]+)%%")) or -1 end
tap(0.86, 0.09) -- the MEMORY column header: sort by memory
local m1, m2, m3 = ramPct(details(1)), ramPct(details(2)), ramPct(details(3))
ui.check(m1 > 0 and m1 >= m2 and m2 >= m3, "sorted by memory: " .. m1 .. " " .. m2 .. " " .. m3)
tap(0.55, 0.09) -- the CPU column header: back to CPU
local c1, c2 = cpuNow(details(1)), cpuNow(details(2))
ui.check(c1 >= 0 and c1 >= c2, "sorted by CPU: " .. c1 .. " " .. c2)
tap(0.30, 0.16) -- the first process: its details
ui.check(#ui.shown == 2, "tapping a process shows its details")
ui.check(type(ui.shown[2].text) == "string" and ui.shown[2].text:find("Process %d+") ~= nil, "details name the process: " .. tostring(ui.shown[2].text))
require("ui/uimanager"):close(ui.shown[2])
ui.check(#ui.shown == 1, "details closed")
tap(0.5, 0.03) -- the title line: nothing
ui.check(#ui.shown == 1, "a tap outside the rows opens nothing")
ui.press("History")
ui.timers(3)
tap(0.5, 0.5) -- taps on a page without tappable areas do nothing
ui.press("Storage")
ui.timers(3) -- the measurement runs on the next tick
ui.press("Launches")
ui.press("Storage")
ui.timers(3)
ui.press("Pause")
ui.check(has("Resume"), "Pause turns into Resume")
ui.timers(2)
ui.press("Resume")
ui.press("Every 2 s")
ui.check(has("Every 5 s"), "interval steps to 5 s")
ui.press("Every 5 s")
ui.press("Every 10 s")
ui.check(has("Every 2 s"), "interval wraps to 2 s")
ui.press("Overview")
ui.timers(4)
