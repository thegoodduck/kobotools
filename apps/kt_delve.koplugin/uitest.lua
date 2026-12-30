-- Scripted UI test (ktmock): play into a fight, play cards, end turns, take rewards through the screens.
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
local function has(pat) return table.concat(ui.labels(), "|"):find(pat) ~= nil end
ui.tapBoard(0.25, 0.4) -- first room tile (floor 1 = fights)
ui.check(has("End turn"), "fight started")
local turns = 0
for it = 1, 80 do
    -- tap each card slot in the hand area, then end the turn
    if has("End turn") then
        for c = 0, 4 do ui.tapBoard((c + 0.5) / 5, 0.65) end
        if has("End turn") then ui.press("End turn"); turns = turns + 1 end
    else
        ui.tapBoard(it % 2 == 0 and 0.3 or 0.85, 0.3) -- reward card / room / camp / shrine tile
        closeDialogs()
    end
end
ui.check(turns > 5, "played turns")
closeDialogs()
ui.press("Deck")
ui.check(topDialog(), "the deck opens in a viewer")
closeDialogs()
ui.press("Rules")
closeDialogs()
ui.press("Daily")
ui.press("Daily run")
ui.tapBoard(0.25, 0.4)
ui.check(has("End turn"), "daily run started")
