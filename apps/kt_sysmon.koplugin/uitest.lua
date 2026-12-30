-- Scripted UI test (ktmock): every page, sorting and process details, the Storage measurement,
-- pause and the interval button.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
-- the dialog a user sees on top (a toast takes no taps), and closing it the way they would:
-- tap an InfoMessage, Close a viewer, Cancel a confirm box or a choice list
local DLG = { InfoMessage = "^infomessage", TextViewer = "^button Close$", ConfirmBox = "^button Cancel$", ButtonDialog = "^button Cancel$" }
local function topDialog()
    for i = #ui.shown, 1, -1 do
        local w = ui.shown[i]
        if type(w) == "table" and not w.toast then return DLG[w.__name] and w or nil end
    end
end
local function closeDialogs()
    for _ = 1, 8 do
        local w = topDialog()
        if not w then return end
        ui.press(DLG[w.__name])
    end
end
-- ui.tapBoard reaches the page board (the widget with the tap handler; the whole screen takes only
-- swipes). It is 976 px high on the 1072 x 1448 screen: the rows below are placed in board pixels.
local BOARD_H = 976
local function tap(fx, fy)
    ui.tapBoard(fx, fy)
    ui.timers(1)
end
for _, b in ipairs({ "Overview", "Processes", "History", "Storage", "Launches", "Pause", "Every 2 s" }) do ui.check(has(b), "button " .. b) end
ui.timers(4) -- a few samples: CPU shares and the session series need two
ui.press("Processes")
-- pause sampling: every sample re-sorts the live processes, and this busy PC changes their CPU shares
-- between two taps; the column headers re-sort the last sample
ui.press("Pause")
-- the details of row i (rows are 66 px from 124 px down the board), closed again
local function details(i)
    tap(0.30, (124 + 33 + (i - 1) * 66) / BOARD_H)
    local d = topDialog()
    local t = d and d.text
    closeDialogs() -- the details stay up until tapped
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
local d = topDialog()
ui.check(#ui.shown == 2 and d and d.__name == "InfoMessage", "tapping a process shows its details")
ui.check(d and type(d.text) == "string" and d.text:find("Process %d+") ~= nil, "details name the process: " .. tostring(d and d.text))
local pid = d and type(d.text) == "string" and d.text:match("Process (%d+)")
closeDialogs()
ui.check(#ui.shown == 1, "details closed by a tap")
ui.check(pid and details(1):match("Process (%d+)") == pid, "a tap at 0.16 of the board is on the first process row")
tap(0.5, 0.03) -- the title line: nothing
ui.check(#ui.shown == 1, "a tap outside the rows opens nothing")
ui.press("Resume")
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
