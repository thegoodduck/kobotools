-- Scripted UI test (ktmock): fill the whole village through taps, undo, switch villages.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("Undo") and has("Daily") and has("New") and has("Rules"), "buttons")
-- the 6 x 6 board sits under a 64 px strip, above the offer panel; tap squares row by row
for r = 0, 5 do for c = 0, 5 do
    ui.tapBoard(0.92, 0.85) -- pick the second offered tile now and then (right half of the offer panel)
    ui.tapBoard((c + 0.5) / 6 * 0.62 + 0.19, 0.08 + (r + 0.5) / 6 * 0.6)
end end
ui.press("Undo")
ui.press("Rules")
ui.press("New")
if has("Cancel") then ui.press("Cancel") end
ui.press("Daily")
if has("Cancel") then ui.press("Cancel") end
