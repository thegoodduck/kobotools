-- Numbers Round solver check: the fast Declare search gives exactly the same best value and
-- expression as the original full search on random rounds, and prints old vs new timings.
--   luajit apps/kt_numbersround.koplugin/test.lua
-- The old search averages ~0.5 s a round, so the default is 50 rounds; for a long run use
-- KT_NR_N=500 KT_NR_SEED=1 (and other seeds), and KT_NR_FAST=20000 for more new-only rounds.
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
local E = dofile(dir .. "/../../tools/lib/engine.lua")(dir .. "/app.lua", { "solveBest" })
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

-- The search as it was before round 32 (copied unchanged, target passed in), kept as the reference.
local function solveBestOld(list, target)
    local bestv, beste = nil, nil
    local function rec(l)
        for _, it in ipairs(l) do
            if not bestv or math.abs(it.v - target) < math.abs(bestv - target) then bestv, beste = it.v, it.e end
        end
        if bestv == target then return true end
        for i = 1, #l do for j = 1, #l do if i ~= j then
            local a, b = l[i], l[j]
            local rest = {} for k = 1, #l do if k ~= i and k ~= j then rest[#rest + 1] = l[k] end end
            local cands = { { a.v + b.v, "(" .. a.e .. "+" .. b.e .. ")" }, { a.v * b.v, a.e .. "×" .. b.e } }
            if a.v > b.v then cands[#cands + 1] = { a.v - b.v, "(" .. a.e .. "−" .. b.e .. ")" } end
            if b.v > 0 and a.v % b.v == 0 then cands[#cands + 1] = { a.v / b.v, a.e .. "÷" .. b.e } end
            for _, cnd in ipairs(cands) do
                if i < j or cnd[2]:find("[−÷]") then
                    rest[#rest + 1] = { v = cnd[1], e = cnd[2] }
                    if rec(rest) then return true end
                    rest[#rest] = nil
                end
            end
        end end end
    end
    rec(list)
    return bestv, beste
end

-- the same draw as newRound() in app.lua
local function shuffle(t) for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end return t end
local function round(large)
    local LARGE = shuffle({ 25, 50, 75, 100 })
    local small = {}
    for i = 1, 10 do small[#small + 1] = i; small[#small + 1] = i end
    shuffle(small)
    local nums = {}
    for i = 1, large do nums[#nums + 1] = LARGE[i] end
    for i = 1, 6 - large do nums[#nums + 1] = small[i] end
    return nums, math.random(101, 999)
end
local function list(nums) local l = {} for i = 1, #nums do l[i] = { v = nums[i], e = tostring(nums[i]) } end return l end
-- evaluate an answer's text, to check it really makes the value it claims
local function eval(s)
    local f = loadstring("return " .. s:gsub("×", "*"):gsub("−", "-"):gsub("÷", "/"))
    return f and f()
end

math.randomseed(tonumber(os.getenv("KT_NR_SEED") or "") or 32)
local N = tonumber(os.getenv("KT_NR_N") or "") or 50
local tOld, tNew, wOld, wNew, missed, hard = 0, 0, 0, 0, 0, nil
for r = 1, N do
    local nums, target = round((r - 1) % 4 + 1)
    local t0 = os.clock()
    local ov, oe = solveBestOld(list(nums), target)
    local t1 = os.clock()
    local nv, ne = E.solveBest(list(nums), target, true)
    local t2 = os.clock()
    local _, shown = E.solveBest(list(nums), target)
    tOld, tNew = tOld + (t1 - t0), tNew + (t2 - t1)
    if t1 - t0 > wOld then wOld = t1 - t0; hard = table.concat(nums, " ") .. " → " .. target end
    if t2 - t1 > wNew then wNew = t2 - t1 end
    if ov ~= target then missed = missed + 1 end
    local tag = table.concat(nums, " ") .. " → " .. target
    check(nv == ov, tag .. ": best value " .. tostring(nv) .. " vs old " .. tostring(ov))
    check(ne == oe, tag .. ": expression " .. tostring(ne) .. " vs old " .. tostring(oe))
    check(eval(shown) == nv, tag .. ": the shown " .. tostring(shown) .. " makes " .. tostring(nv))
end
print(string.format("%d rounds (%d with the target out of reach)", N, missed))
print(string.format("old search: average %.1f ms, worst %.0f ms (%s)", tOld / N * 1000, wOld * 1000, hard))
print(string.format("new search: average %.1f ms, worst %.1f ms", tNew / N * 1000, wNew * 1000))
check(tNew < tOld, "the new search is faster overall")

-- many more rounds with the new search alone: its answer is real, and no closer value exists
-- (checked with a plain values-only search of every subset, written separately here)
local function closestAny(nums, target)
    local best = math.huge
    local function rec(vals)
        for _, v in ipairs(vals) do local d = math.abs(v - target); if d < best then best = d end end
        if best == 0 then return end
        for i = 1, #vals do for j = i + 1, #vals do
            local a, b = vals[i], vals[j]
            if a < b then a, b = b, a end
            local rest = {}
            for k = 1, #vals do if k ~= i and k ~= j then rest[#rest + 1] = vals[k] end end
            local outs = { a + b, a * b }
            if a > b then outs[#outs + 1] = a - b end
            if a % b == 0 then outs[#outs + 1] = a / b end
            for _, o in ipairs(outs) do rest[#rest + 1] = o; rec(rest); rest[#rest] = nil; if best == 0 then return end end
        end end
    end
    rec(nums)
    return best
end
local F = tonumber(os.getenv("KT_NR_FAST") or "") or 300
local tF, wF, wTag = 0, 0, ""
for r = 1, F do
    local nums, target = round((r - 1) % 4 + 1)
    local t0 = os.clock()
    local nv, ne = E.solveBest(list(nums), target)
    local d = os.clock() - t0
    tF = tF + d
    if d > wF then wF = d; wTag = table.concat(nums, " ") .. " → " .. target end
    local tag = table.concat(nums, " ") .. " → " .. target
    check(eval(ne) == nv, tag .. ": the shown " .. tostring(ne) .. " makes " .. tostring(nv))
    if r <= 100 then check(math.abs(nv - target) == closestAny(nums, target), tag .. ": nothing gets closer than " .. nv) end
end
print(string.format("new search alone, %d rounds: average %.1f ms, worst %.1f ms (%s)", F, tF / F * 1000, wF * 1000, wTag))

-- the original wrote this one as 8×(50+(25+100)÷75÷3), which reads as 8×50.55…
local v0, e0 = E.solveBest(list({ 25, 50, 75, 100, 3, 8 }), 440)
check(v0 == 440 and eval(e0) == 440, "25 50 75 100 3 8 → 440 is shown as " .. tostring(e0))
check(select(2, E.solveBest(list({ 25, 50, 75, 100, 3, 8 }), 440, true)) == "8×(50+(25+100)÷75÷3)", "old text kept for the comparison")

-- hand-picked rounds: an unreachable target, an instant hit, and a one-number list
local v, e = E.solveBest(list({ 1, 1, 1, 1, 1, 1 }), 999)
check(v == 9 and eval(e) == 9, "six ones get as close as 9 to 999 (" .. tostring(v) .. ")")
v, e = E.solveBest(list({ 100, 5, 3, 2, 1, 1 }), 100)
check(v == 100 and e == "100", "a number equal to the target is the answer")
v, e = E.solveBest(list({ 7 }), 500)
check(v == 7 and e == "7", "one number on its own")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
