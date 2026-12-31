-- Scripted UI test (ktmock): New 6x6 and switch to 8x8 a few times (each makes a new puzzle and
-- must never fall back to "try New"), then fill a cell, clear it and check.
local ui = ...
local function labels() return table.concat(ui.labels(), "|") end
local function has(pat) return labels():find(pat, 1, true) ~= nil end
ui.check(has("New") and has("Exit"), "buttons")
local t0, worst = os.clock(), 0
for k = 1, 6 do
    local t = os.clock()
    if k % 2 == 0 then
        if has("6x6") then ui.press("6x6") else ui.press("8x8") end
    else ui.press("New") end
    ui.timers(3)
    worst = math.max(worst, os.clock() - t)
    ui.check(not has("Could not generate"), "puzzle " .. k .. " generated")
end
print(string.format("kakuro uitest: 6 puzzles in %.0f ms, slowest %.0f ms", (os.clock() - t0) * 1000, worst * 1000))
if has("6x6") then ui.press("6x6"); ui.timers(3) end -- end on 8x8 for the screenshot
for fx = 0.2, 0.9, 0.1 do ui.tapBoard(fx, fx) ui.press("button 5") end
ui.press("Check")
ui.press("Clr")
ui.check(has("8x8"), "8x8 shown")
