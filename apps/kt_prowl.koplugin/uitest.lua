-- Scripted UI test (ktmock): get caught and undo, then let Hint play heist 1 to the end panel,
-- go on to heist 2, restart, open the heist list, the daily heist and the rules.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("Undo") and has("Wait") and has("Hint") and has("Restart") and has("Heists") and has("Rules"), "buttons")
ui.press("Undo") -- nothing to undo yet: must not break
-- wait a few turns, step around by tapping the board
for _ = 1, 3 do ui.press("Wait") end
for r = 1, 9 do for c = 1, 7 do ui.tapBoard((c - 0.5) / 7, 0.07 + (r - 0.5) / 9 * 0.92) end end
-- whatever happened, undo all the way back (also undoes a capture)
for _ = 1, 80 do ui.press("Undo") end
ui.press("Restart")
if has("Cancel") then ui.press("Cancel") end
-- hints play the whole heist (heist 1 needs about 20 moves)
for _ = 1, 60 do ui.press("Hint") end
-- heist 1 is cleared and recorded (the end panel shows)
local f = io.open((os.getenv("KT_MOCK_DATA") or "") .. "/prowl/state.lua")
local saved = f and f:read("*a") or ""
if f then f:close() end
ui.check(saved:find('%["cleared"%] = 1') ~= nil, "heist 1 cleared and saved")
-- the end panel sits over the middle of the board: tap it for heist 2
ui.tapBoard(0.5, 0.5)
for _ = 1, 5 do ui.press("Hint") end
ui.press("Restart")
if has("Cancel") then ui.press("Cancel") end
ui.press("Heists")
if has("Heist 1") then ui.press("Heist 1") end
ui.press("Heists")
if has("Daily heist") then ui.press("Daily heist") end
for _ = 1, 3 do ui.press("Hint") end
ui.press("Rules")
