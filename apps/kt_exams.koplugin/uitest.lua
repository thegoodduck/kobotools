-- Scripted UI test (ktmock). With KT_EXAMS_SEEDED=1 the caller seeded Maths dated "soon" (unreadable),
-- Physics today (8 topics, 3 revised) and French later.
local ui = ...
local l = table.concat(ui.labels(), "|")
if os.getenv("KT_EXAMS_SEEDED") == "1" then
    ui.check(l:find("Today: Physics — 5 topics left to revise", 1, true) ~= nil, "summary picks today's exam, not the unreadable one")
    local p, m = l:find("Physics", 1, true), l:find("Maths", 1, true)
    ui.check(p and m and p < m, "unreadable date sorts last")
else
    ui.check(l:find("No upcoming exams", 1, true) ~= nil, "empty summary")
end
