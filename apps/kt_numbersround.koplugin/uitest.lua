-- Scripted UI test (ktmock): Declare 20 rounds in a row (each runs the best-answer search),
-- with every Large setting, then play a move, undo it and start a new round.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("Declare") and has("Undo") and has("New"), "buttons")
local t0, worst = os.clock(), 0
for k = 1, 20 do
    if k % 5 == 0 then for _, l in ipairs(ui.labels()) do if l:find("^Large") then ui.press(l:gsub("%p", "%%%0")) break end end end
    local t = os.clock()
    ui.press("Declare")
    worst = math.max(worst, os.clock() - t)
end
print(string.format("numbersround uitest: 20 Declares in %.0f ms, slowest %.0f ms", (os.clock() - t0) * 1000, worst * 1000))
-- pick two numbers and an operator by tapping the board, then undo
ui.tapBoard(0.15, 0.3); ui.tapBoard(0.1, 0.95); ui.tapBoard(0.5, 0.3)
ui.press("Undo")
ui.press("New")
ui.check(has("Declare"), "still running")
