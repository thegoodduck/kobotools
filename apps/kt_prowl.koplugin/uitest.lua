-- Scripted UI test (ktmock): get caught and undo, then let Hint play heist 1 to the end panel,
-- go on to heist 2, restart, open the heist list, the daily heist and the rules.
local ui = ...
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
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
ui.check(has("Undo") and has("Wait") and has("Hint") and has("Restart") and has("Heists") and has("Rules"), "buttons")
ui.press("Undo") -- nothing to undo yet: must not break
-- wait a few turns, step around by tapping the board
for _ = 1, 3 do ui.press("Wait") end
for r = 1, 9 do for c = 1, 7 do ui.tapBoard((c - 0.5) / 7, 0.07 + (r - 0.5) / 9 * 0.92) end end
-- whatever happened, undo all the way back (also undoes a capture)
for _ = 1, 80 do ui.press("Undo") end
closeDialogs()
ui.press("Restart")
closeDialogs()
-- hints play the whole heist (heist 1 needs about 20 moves)
for _ = 1, 60 do ui.press("Hint") closeDialogs() end
-- heist 1 is cleared and recorded (the end panel shows)
local f = io.open((os.getenv("KT_MOCK_DATA") or "") .. "/prowl/state.lua")
local saved = f and f:read("*a") or ""
if f then f:close() end
ui.check(saved:find('%["cleared"%] = 1') ~= nil, "heist 1 cleared and saved")
-- the end panel sits over the middle of the board: tap it for heist 2
ui.tapBoard(0.5, 0.5)
for _ = 1, 5 do ui.press("Hint") closeDialogs() end
ui.press("Restart")
closeDialogs()
ui.press("Heists")
ui.press("^menu item Heist 1 ") -- (not Heist 10: still locked)
ui.check(not topDialog() and ui.shown[#ui.shown].__name ~= "Menu", "heist 1 picked from the list")
closeDialogs()
ui.press("Heists")
ui.press("^menu item Daily heist")
ui.check(ui.shown[#ui.shown].__name ~= "Menu", "daily heist picked from the list")
closeDialogs()
for _ = 1, 3 do ui.press("Hint") closeDialogs() end
ui.press("Rules")
ui.check(topDialog(), "rules open in a viewer")
closeDialogs()
ui.check(not topDialog(), "no dialog left open")
