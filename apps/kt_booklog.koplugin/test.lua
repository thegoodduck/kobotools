-- Book Log: status changes keep the finish date; yearly stats. Run from the repo root:
-- luajit apps/kt_booklog.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_booklog.koplugin/app.lua", { "validDate", "setStatus", "yearStats" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
eq(E.validDate("2028-02-29"), true, "Feb 29 2028"); eq(E.validDate("2027-02-29"), false, "no Feb 29 2027")
eq(E.validDate("2026-12-31"), true, "Dec 31"); eq(E.validDate("2026-13-01"), false, "month 13")
eq(E.validDate("2026-1-5"), false, "short form"); eq(E.validDate(nil), false, "nil")

local today = "2026-12-30"
local b = { title = "Dune", status = "finished", finished = "2026-03-14", rating = 5 }
E.setStatus(b, "reading", today)
eq(b.status, "reading", "now reading"); eq(b.finished, nil, "no finish date while reading")
E.setStatus(b, "finished", today)
eq(b.finished, "2026-03-14", "mis-tap undone: the March date comes back (was re-dated to today)")
eq(b.finished_was, nil, "nothing left aside")
E.setStatus(b, "toread", today); E.setStatus(b, "reading", today); E.setStatus(b, "finished", today)
eq(b.finished, "2026-03-14", "kept through two moves")
local nb = { title = "New", status = "toread" }
E.setStatus(nb, "finished", today)
eq(nb.finished, today, "first finish is today")
E.setStatus(nb, "finished", "2027-01-01")
eq(nb.finished, today, "same status again changes nothing")

-- year boundary: a book finished Dec 31 counts for 2026, Jan 1 for 2027
local books = {
    { status = "finished", finished = "2026-12-31", rating = 4, title = "A" },
    { status = "finished", finished = "2027-01-01", rating = 5, title = "B" },
    { status = "finished", finished = "2026-01-15", rating = 0, title = "C" },
    { status = "finished", finished = "2026-01-20", rating = 2, title = "D" },
    { status = "reading", title = "E", finished_was = "2026-05-01" },
    { status = "finished", finished = "2028-02-29", rating = 3, title = "F" },
}
local c, pm, avg, best = E.yearStats(books, 2026)
eq(c, 3, "3 finished in 2026"); eq(pm[12], 1, "December"); eq(pm[1], 2, "January"); eq(pm[5], 0, "set-aside date not counted")
eq(avg, 3, "average of rated books only (4 and 2)"); eq(best.title, "A", "top rated")
c, pm, avg, best = E.yearStats(books, 2027)
eq(c, 1, "2027"); eq(pm[1], 1, "Jan 2027"); eq(best.title, "B", "2027 top")
c, pm = E.yearStats(books, 2028)
eq(pm[2], 1, "Feb 29 2028 in February")
c, pm, avg, best = E.yearStats({}, 2026)
eq(c, 0, "empty"); eq(avg, nil, "no average for an empty year"); eq(best, nil, "no top book")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
