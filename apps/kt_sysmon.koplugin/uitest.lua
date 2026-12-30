-- Scripted UI test (ktmock): every page, the Storage measurement, pause and the interval button.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
for _, b in ipairs({ "Overview", "Processes", "Launches", "Storage", "Pause", "Every 2 s" }) do ui.check(has(b), "button " .. b) end
ui.press("Storage")
ui.timers(3) -- the measurement runs on the next tick
ui.press("Processes")
ui.press("Launches")
ui.press("Storage")
ui.timers(3)
ui.press("Pause")
ui.check(has("Resume"), "Pause turns into Resume")
ui.press("Resume")
ui.press("Every 2 s")
ui.check(has("Every 5 s"), "interval steps to 5 s")
ui.press("Overview")
ui.timers(4)
