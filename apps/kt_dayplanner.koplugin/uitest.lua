-- Scripted UI test (ktmock): taps land on the right hour in the two-column day grid.
local ui = ...
local function topTitle() local d = ui.shown[#ui.shown]; return tostring(d and (d.title or d.text) or "") end
local function close() local d = ui.shown[#ui.shown]; require("ui/uimanager"):close(d) end
for _, c in ipairs({ { 0.25, 0.02, "06:00" }, { 0.25, 0.98, "14:00" }, { 0.75, 0.02, "15:00" }, { 0.75, 0.98, "23:00" }, { 0.6, 0.5, "19:00" } }) do
    ui.tapBoard(c[1], c[2])
    ui.check(topTitle():find(c[3], 1, true) ~= nil, "tap " .. c[1] .. "," .. c[2] .. " opens " .. c[3] .. " (got " .. topTitle() .. ")")
    close()
end
-- plan an hour: type text, pick a category; the box is filled and survives a day forward and back
ui.tapBoard(0.75, 0.02)
ui.shown[#ui.shown]:setInputText("Stairs x10")
ui.press("^button OK$")
local labels = table.concat(ui.labels(), "|")
ui.check(labels:find("Exercise", 1, true) ~= nil, "category list shown")
ui.press("Exercise")
ui.press("Day ▶")
ui.press("◀ Day")
ui.tapBoard(0.75, 0.02)
local d = ui.shown[#ui.shown]
ui.check(tostring(d.input) == "Stairs x10", "15:00 holds the plan (got " .. tostring(d.input) .. ")")
close()
