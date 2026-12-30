-- Scripted UI test (ktmock): move and attack through the board, end turns, use every button.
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
ui.check(has("End turn") and has("Undo move") and has("Next hero"), "buttons")
-- the field is 8 x 10 under a strip at the top; heroes start on the bottom row
for turn = 1, 40 do
    for h = 1, 4 do
        closeDialogs()
        ui.press("Next hero")
        -- try a move one or two squares up, then tap the squares around for a target
        ui.tapBoard((3 + (turn + h) % 4 + 0.5) / 8, 0.95 - (turn % 6) * 0.08)
        for k = 1, 6 do closeDialogs() ui.tapBoard(((turn * 3 + k) % 8 + 0.5) / 8, 0.12 + ((turn + k) % 10) * 0.085) end
        closeDialogs()
        ui.press("Wait")
    end
    closeDialogs()
    ui.press("Undo move")
    closeDialogs()
    ui.press("End turn")
    closeDialogs() -- the enemies' moves, a battle's end
    ui.tapBoard(0.5, 0.55) -- "Next battle" / "New campaign" panel when it shows
end
closeDialogs()
ui.press("Log")
closeDialogs()
ui.press("Rules")
ui.check(topDialog(), "rules open in a viewer")
closeDialogs()
ui.press("Daily")
ui.press("Daily campaign")
ui.check(has("End turn"), "daily campaign started")
ui.check(not topDialog(), "no dialog left open")
