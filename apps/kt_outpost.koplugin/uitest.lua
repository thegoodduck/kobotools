-- Scripted UI test (ktmock): build through the lot dialog, run sols, open research, the log and the rules.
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
ui.press("Research")
ui.check(topDialog(), "research opens a list")
closeDialogs()
for i = 1, 45 do
    closeDialogs() -- a sol's events
    ui.press("Next sol")
end
closeDialogs()
ui.press("Research") -- (does nothing once the colony is lost)
closeDialogs()
ui.press("Log")
closeDialogs()
ui.press("Rules")
ui.check(topDialog(), "rules open in a viewer")
closeDialogs()
ui.check(not topDialog(), "no dialog left open")
