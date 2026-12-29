-- Scripted UI test (ktmock): KT_MOCK_SCRIPT=apps/kt_bastion.koplugin/uitest.lua luajit tools/ktmock/ktmock.lua bastion
local ui = ...
local B = require("ktbastion")
-- find a grass tile next to the road by tapping tiles until the build dialog shows
local built = 0
for r = 0, 11 do
    for c = 0, 8 do
        if built >= 3 then break end
        ui.tapBoard((c + 0.5) / 9 * 0.7, (r + 0.5) / 12)
        local labels = table.concat(ui.labels(), "|")
        if labels:find("Archer — 10 gold") then
            ui.press("Archer — 10 gold")
            built = built + 1
        elseif labels:find("Cancel") then ui.press("Cancel") end
    end
end
ui.check(built == 3, "built 3 archers through the dialog (" .. built .. ")")
ui.check(table.concat(ui.labels(), "|"):find("Wave 1"), "start button shows the next wave")
ui.press("Wave 1")
ui.press("Step")
ui.press("Finish wave")
ui.check(table.concat(ui.labels(), "|"):find("Wave 2"), "after finishing, the button offers wave 2")
-- tap a tower: the upgrade dialog
for r = 0, 11 do for c = 0, 8 do
    ui.tapBoard((c + 0.5) / 9 * 0.7, (r + 0.5) / 12)
    local labels = table.concat(ui.labels(), "|")
    if labels:find("Upgrade to level 2") then ui.press("Upgrade to level 2"); goto done end
    if labels:find("Cancel") then ui.press("Cancel") end
end end
ui.check(false, "found a tower to upgrade")
::done::
for _ = 1, 4 do ui.press("Finish wave") end
ui.press("Rules")
