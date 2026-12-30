-- Math Drill: every generated question has the right integer answer within its level's ranges.
-- Run from the repo root: luajit apps/kt_mathdrill.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_mathdrill.koplugin/app.lua", { "gen", "nextQ", "LEVELS", "OPS", "ROUND" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function int(x) return x == math.floor(x) end
eq(E.ROUND, 20, "20 questions")
eq(E.OPS[2].sym, "−", "minus sign"); eq(E.OPS[3].sym, "×", "times sign"); eq(E.OPS[4].sym, "÷", "division sign")
for seed = 1, 3 do
    math.randomseed(seed * 7919)
    for lvl = 1, 3 do
        local L = E.LEVELS[lvl]
        local wrong, ranges = 0, 0
        for op = 1, 4 do
            for _ = 1, 2000 do
                local q = E.gen(op, lvl)
                local truth = (op == 1 and q.a + q.b) or (op == 2 and q.a - q.b) or (op == 3 and q.a * q.b) or (q.a / q.b)
                if q.ans ~= truth or not int(q.ans) or not int(q.a) or not int(q.b) or q.ans < 0 then wrong = wrong + 1 end
                if q.sym ~= E.OPS[op].sym then wrong = wrong + 1 end
                local inr = function(v, r) return v >= r[1] and v <= r[2] end
                if op <= 2 and not (inr(q.a, L.add) and inr(q.b, L.add)) then ranges = ranges + 1 end
                if op == 2 and q.a < q.b then ranges = ranges + 1 end
                if op == 3 and not (inr(q.a, L.mulA) and inr(q.b, L.mulB)) then ranges = ranges + 1 end
                if op == 4 and not (inr(q.b, L.divB) and inr(q.ans, L.divQ) and q.a % q.b == 0) then ranges = ranges + 1 end
            end
        end
        eq(wrong, 0, "seed " .. seed .. " level " .. lvl .. ": wrong answers")
        eq(ranges, 0, "seed " .. seed .. " level " .. lvl .. ": operands out of range")
    end
end
-- a few by hand
eq(E.LEVELS[1].mulA[2] * E.LEVELS[1].mulB[2], 100, "level 1 tables up to 10 x 10")
eq(E.LEVELS[3].add[2], 999, "level 3 numbers up to 999")
-- no question twice in a row
math.randomseed(42)
local rep, prev = 0, nil
for _ = 1, 5000 do
    local q = E.nextQ(3, 1, prev)
    if prev and q.a == prev.a and q.b == prev.b then rep = rep + 1 end
    prev = q
end
eq(rep, 0, "no immediate repeats in 5000 level-1 multiplications")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
