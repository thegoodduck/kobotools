-- Scripted UI test (ktmock): build through the lot dialog, run sols, open research, the log and the rules.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("Next sol"), "Next sol button")
-- lot 1 (top-left) is empty: the build dialog lists buildings
ui.tapBoard(0.12, 0.35)
ui.check(has("Greenhouse — 6 metal"), "build dialog lists the greenhouse")
ui.press("Greenhouse — 6 metal")
ui.check(not has("Greenhouse — 6 metal"), "dialog closed after building")
-- tap the new greenhouse: its menu
ui.tapBoard(0.12, 0.35)
ui.check(has("Switch off (frees its worker and power)"), "building menu")
ui.press("Switch off")
for i = 1, 45 do
    if has("Next sol") then ui.press("Next sol") end
    if has("Cancel") then ui.press("Cancel") end
end
ui.press("Research")
if has("Cancel") then ui.press("Cancel") end
ui.press("Log")
ui.press("Rules")
