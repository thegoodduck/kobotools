-- Scripted UI test (ktmock). With KT_GRAT_SEEDED=1 the caller seeded entries for yesterday and the
-- day before (none for today): the streak must read 2, not 0.
local ui = ...
local l = table.concat(ui.labels(), "|")
if os.getenv("KT_GRAT_SEEDED") == "1" then
    ui.check(l:find("2 entries · streak 2 days", 1, true) ~= nil, "streak counts up to yesterday while today is pending")
else
    ui.check(l:find("Write three good things", 1, true) ~= nil, "empty journal prompt")
end
