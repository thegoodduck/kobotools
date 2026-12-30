-- Scripted UI test (ktmock). With KT_ITIN_SEEDED=1 the caller seeded a trip "Rome" with stops at
-- 10:00 ("Colosseum"), 9:00 ("Breakfast") and one dated "tomorrow" ("Lunch").
local ui = ...
local function labels() return table.concat(ui.labels(), "|") end
if os.getenv("KT_ITIN_SEEDED") == "1" then
    ui.press("Rome")
    local l = labels()
    local a, b = l:find("9:00  Breakfast", 1, true), l:find("10:00  Colosseum", 1, true)
    ui.check(a and b and a < b, "9:00 listed before 10:00")
    ui.check(l:find("tomorrow  Lunch", 1, true) ~= nil, "stop with a text date is shown, not a crash")
    ui.press("⬆ All trips")
end
ui.check(labels():find("New trip", 1, true) ~= nil, "trip list")
