-- Scripted UI test (ktmock): move and attack through the board, end turns, use every button.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("End turn") and has("Undo move") and has("Next hero"), "buttons")
-- the field is 8 x 10 under a strip at the top; heroes start on the bottom row
for turn = 1, 40 do
    for h = 1, 4 do
        ui.press("Next hero")
        -- try a move one or two squares up, then tap the squares around for a target
        ui.tapBoard((3 + (turn + h) % 4 + 0.5) / 8, 0.95 - (turn % 6) * 0.08)
        for k = 1, 6 do ui.tapBoard(((turn * 3 + k) % 8 + 0.5) / 8, 0.12 + ((turn + k) % 10) * 0.085) end
        ui.press("Wait")
    end
    ui.press("Undo move")
    ui.press("End turn")
    if has("Cancel") then ui.press("Cancel") end
    ui.tapBoard(0.5, 0.55) -- "Next battle" / "New campaign" panel when it shows
end
ui.press("Log")
ui.press("Rules")
ui.press("Daily")
ui.press("Daily campaign")
ui.check(has("End turn"), "daily campaign started")
