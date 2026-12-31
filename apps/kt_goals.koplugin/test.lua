-- Goals: deadline text. Run from the repo root: luajit apps/kt_goals.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_goals.koplugin/app.lua", { "dueText", "pageLayout", "pageOf" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function num(s) local y, m, d = s:match("(%d+)-(%d+)-(%d+)"); return math.floor(os.time{ year = y, month = m, day = d, hour = 12 } / 86400) end
local today = num("2026-12-30")
eq(E.dueText(num("2026-12-31"), today), "1 day left", "tomorrow")
eq(E.dueText(num("2027-01-01"), today), "2 days left", "across New Year")
eq(E.dueText(num("2026-12-30"), today), "due today", "today")
eq(E.dueText(num("2026-12-29"), today), "1 day overdue", "yesterday (was \"-1 days left\")")
eq(E.dueText(num("2026-12-01"), today), "29 days overdue", "past")
eq(E.dueText(num("2028-02-29"), num("2028-02-28")), "1 day left", "Feb 29 2028")
eq(E.dueText(num("2027-03-15"), num("2027-03-13")), "2 days left", "across DST start")
eq(E.dueText(num("2027-11-08"), num("2027-11-06")), "2 days left", "across DST end")
eq(E.dueText(nil, today), nil, "no deadline")
-- rows stay 140..150 px (the name, the numbers and the bar never overlap): with many goals they go on pages (board 976 px high on the Clara Colour)
local H = 976
local function lay(nn) local per, rh, pages, ph = E.pageLayout(nn, H) return per .. "/" .. rh .. "/" .. pages .. "/" .. ph end
eq(lay(0), "1/150/1/0", "no goals")
eq(lay(3), "3/150/1/0", "3 goals, full rows")
eq(lay(6), "6/150/1/0", "6 goals fit at 150")
eq(lay(7), "6/146/2/100", "7 goals: 2 pages of 6, rows 146 px")
eq(lay(15), "6/146/3/100", "15 goals: 3 pages")
for nn = 1, 60 do
    for _, h in ipairs({ 600, 976, 1200 }) do
        local per, rh, pages, ph = E.pageLayout(nn, h)
        n = n + 1
        if rh < 140 or per * rh + ph > h or per * pages < nn or (pages > 1 and ph == 0) then
            bad = bad + 1; print("FAIL layout " .. nn .. " goals in " .. h .. " px: " .. per .. "/" .. rh .. "/" .. pages .. "/" .. ph)
        end
    end
end
eq(E.pageOf(1, 6), 1, "goal 1 on page 1"); eq(E.pageOf(6, 6), 1, "goal 6 on page 1")
eq(E.pageOf(7, 6), 2, "goal 7 on page 2"); eq(E.pageOf(15, 6), 3, "goal 15 on page 3")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
