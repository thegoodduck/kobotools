-- Scripted UI test (ktmock): play into a fight, play cards, end turns, take rewards through the screens.
local ui = ...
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
        if has("Cancel") then ui.press("Cancel") end
    end
end
ui.check(turns > 5, "played turns")
ui.press("Deck")
ui.press("Rules")
ui.press("Daily")
ui.press("Daily run")
ui.tapBoard(0.25, 0.4)
ui.check(has("End turn"), "daily run started")
