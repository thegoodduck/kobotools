-- Tests for Word Guess's rules part (daily pick, scoring): luajit apps/kt_wordguess.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_wordguess.koplugin/app.lua", { "WORDS", "evaluate", "dayCount", "dailyWordFor" })
local n, failed = 0, 0
local function check(ok, msg)
    n = n + 1
    if not ok then failed = failed + 1; print("FAIL: " .. msg) end
end

local W = E.WORDS
check(#W > 300, "word list loaded (" .. #W .. ")")
for _, w in ipairs(W) do check(#w == 5 and w:match("^%u+$"), "five capital letters: " .. w) end

-- scoring: c = right place, p = elsewhere, a = absent; repeated letters counted once each
local function ev(g, w) return table.concat(E.evaluate(g, w)) end
check(ev("CRANE", "CRANE") == "ccccc", "all right")
check(ev("EERIE", "THEME") == "paaac" or ev("EERIE", "THEME") == "apaac", "double letters: " .. ev("EERIE", "THEME"))
check(ev("ABBEY", "BABES") == "ppcca", "swapped letters: " .. ev("ABBEY", "BABES"))

-- the civil day count matches the calendar (checked against os.time at local noon)
local t0 = os.time{ year = 2026, month = 1, day = 1, hour = 12 }
local d0 = E.dayCount("20260101")
for i = 0, 3 * 366 do
    local key = os.date("%Y%m%d", t0 + i * 86400 + 3600) -- +1 h keeps us inside the day across DST changes
    local want = d0 + math.floor((os.time{ year = tonumber(key:sub(1, 4)), month = tonumber(key:sub(5, 6)), day = tonumber(key:sub(7, 8)), hour = 12 } - t0) / 86400 + 0.5)
    check(E.dayCount(key) == want, "day count for " .. key)
end
check(E.dayCount("20000301") == 0 and E.dayCount("20000229") == -1 and E.dayCount("21000301") - E.dayCount("21000228") == 1, "leap years")

-- the daily word: the same for a date wherever and whenever it is asked, a real word,
-- and every word once before any comes back
check(E.dailyWordFor("20261230") == E.dailyWordFor("20261230"), "same word for the same date")
local key0 = os.time{ year = 2027, month = 1, day = 1, hour = 12 }
local isWord = {}
for _, w in ipairs(W) do isWord[w] = true end
-- ten years from 2027-01-01: each round of #W days (as counted from 2000-03-01) holds every word once,
-- and no word comes back within GAP days across a round's end
local last, minGap, rounds, okRounds = {}, math.huge, {}, 0
local days = 10 * 365
for i = 0, days - 1 do
    local key = os.date("%Y%m%d", key0 + i * 86400 + 3600)
    local w = E.dailyWordFor(key)
    check(isWord[w], "daily pick is a list word")
    if last[w] then minGap = math.min(minGap, i - last[w]) end
    last[w] = i
    local r = math.floor(E.dayCount(key) / #W)
    rounds[r] = rounds[r] or {}
    rounds[r][w] = (rounds[r][w] or 0) + 1
end
local full = 0
for r, t in pairs(rounds) do
    local k, dup = 0, false
    for _, c in pairs(t) do k = k + 1; if c > 1 then dup = true end end
    check(not dup, "round " .. r .. " has no repeated word")
    if k == #W then full = full + 1 end
end
print(string.format("daily words over %d days: %d full rounds of %d words, shortest gap before a word comes back %d days", days, full, #W, minGap))
check(full >= 8, "full rounds hold every word")
check(minGap >= 30, "a word does not come back within a month (shortest gap " .. minGap .. ")")
-- shuffled, not alphabetical: neighbouring days are far apart in the list on average
local idx = {}
for i, w in ipairs(W) do idx[w] = i end
local jump = 0
for i = 1, 60 do
    local a = idx[E.dailyWordFor(os.date("%Y%m%d", key0 + (i - 1) * 86400 + 3600))]
    local b = idx[E.dailyWordFor(os.date("%Y%m%d", key0 + i * 86400 + 3600))]
    jump = jump + math.abs(a - b)
end
check(jump / 60 > #W / 5, "daily order is shuffled (mean jump " .. jump / 60 .. ")")

print(string.format("%d checks, %d failed", n, failed))
os.exit(failed == 0 and 0 or 1)
