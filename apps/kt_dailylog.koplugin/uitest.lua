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
-- Feb 28 in a year with no Feb 29 shows the Feb 29 memories: reopen on a saved log with the clock on
-- 2027-02-28 (os.date is set back afterwards)
local UIManager = require("ui/uimanager")
local DATA = (os.getenv("KT_MOCK_DATA") or "") .. "/dailylog/"
os.execute("mkdir -p '" .. DATA .. "'")
local f = assert(io.open(DATA .. "state.lua", "w"))
f:write('return { log = { ["2024-02-29"] = "leap day walk", ["2025-02-28"] = "snow", ["2027-02-27"] = "yesterday" } }\n')
f:close()
local real_date = os.date
local feb28 = os.time{ year = 2027, month = 2, day = 28, hour = 12 }
os.date = function(fmt, t) return real_date(fmt, t or feb28) end
for i = #ui.shown, 1, -1 do UIManager:close(ui.shown[i]) end
local ok, e = pcall(_G.KT_APPS.dailylog, function() end)
ui.check(ok, "reopen: " .. tostring(e))
l = table.concat(ui.labels(), "|")
os.date = real_date
local a, b = l:find("On this day 2025: snow", 1, true), l:find("On this day 2024 (29 Feb): leap day walk", 1, true)
ui.check(a and b and a < b, "Feb 28 2027 shows 2025 then the 2024 leap-day entry (" .. l .. ")")
ui.check(l:find("Streak: 1 day|", 1, true) ~= nil, "streak counts yesterday")
