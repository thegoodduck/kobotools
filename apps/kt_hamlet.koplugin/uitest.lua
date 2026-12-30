-- Scripted UI test (ktmock): fill the whole village through taps, undo, switch villages.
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
ui.check(has("Undo") and has("Daily") and has("New") and has("Rules"), "buttons")
-- the 6 x 6 board sits under a 64 px strip, above the offer panel; tap squares row by row
for r = 0, 5 do for c = 0, 5 do
    ui.tapBoard(0.92, 0.85) -- pick the second offered tile now and then (right half of the offer panel)
    ui.tapBoard((c + 0.5) / 6 * 0.62 + 0.19, 0.08 + (r + 0.5) / 6 * 0.6)
end end
closeDialogs() -- the village is full: its score message
ui.press("Undo")
ui.press("Rules")
ui.check(topDialog(), "rules open in a viewer")
closeDialogs()
ui.press("New")
ui.check(topDialog(), "New asks first")
closeDialogs()
ui.press("Daily")
closeDialogs()
ui.check(not topDialog(), "no dialog left open")
