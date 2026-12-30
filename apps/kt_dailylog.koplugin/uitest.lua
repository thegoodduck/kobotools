-- Scripted UI test (ktmock). With KT_DLOG_SEEDED=1 the caller seeded today's month-day in 2019, 2024
-- and 2021, plus yesterday: "On this day" lines come newest year first, streak counts yesterday.
local ui = ...
local l = table.concat(ui.labels(), "|")
if os.getenv("KT_DLOG_SEEDED") == "1" then
    local a, b, c = l:find("On this day 2024", 1, true), l:find("On this day 2021", 1, true), l:find("On this day 2019", 1, true)
    ui.check(a and b and c and a < b and b < c, "on-this-day newest first")
    ui.check(l:find("Streak: 1 day|", 1, true) ~= nil, "streak 1 day (today still open)")
end
ui.check(l:find("Write today's line", 1, true) ~= nil, "today's prompt")
