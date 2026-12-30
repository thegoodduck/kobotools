-- Scripted UI test (ktmock): pressing Hint again and again finishes a fresh puzzle (the app then counts it solved).
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("Hint"), "Hint button")
-- a stray line first: the hint takes it away again if it is wrong
ui.tapBoard(0.5, 0.5)
for _ = 1, 90 do ui.press("Hint"); ui.settle() end

