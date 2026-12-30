-- Scripted UI test (ktmock): take a dose, rename the medicine, the dose still counts for today.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("○ Vitamin D"), "default medicine, not taken")
ui.press("○ Vitamin D")
ui.press("Take a dose now")
ui.check(has("✓ Vitamin D"), "taken")
ui.press("✓ Vitamin D")
ui.press("Edit")
local d = ui.shown[#ui.shown]
d.fields[1].text = "Vitamin D3"
ui.press("^button Save$")
ui.check(has("✓ Vitamin D3"), "renamed medicine keeps today's dose")
ui.check(not has("○ Vitamin D3"), "not shown as untaken")
