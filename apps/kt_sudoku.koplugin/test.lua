-- Sudoku generator check: every puzzle is valid, matches its solution and has exactly one solution.
--   luajit apps/kt_sudoku.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
local E = dofile(dir .. "/../../tools/lib/engine.lua")(dir .. "/app.lua", { "generate", "countSolutions", "logicSolve", "SUDOKU_LEVELS" })
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end
math.randomseed(tonumber(os.getenv("KT_SEED") or "") or 7)

local function validSolution(s)
    for k = 0, 8 do
        local row, col, box = {}, {}, {}
        for j = 0, 8 do
            local r = s[k * 9 + j + 1]
            local c = s[j * 9 + k + 1]
            local b = s[(math.floor(k / 3) * 3 + math.floor(j / 3)) * 9 + (k % 3) * 3 + j % 3 + 1]
            if not r or r < 1 or r > 9 or row[r] or col[c] or box[b] then return false end
            row[r], col[c], box[b] = true, true, true
        end
    end
    return true
end

local per = tonumber(os.getenv("KT_SUDOKU_N") or "") or 8
local achieved = 0
for level = 1, #E.SUDOKU_LEVELS do
    for n = 1, per do
        local puz, sol, ok = E.generate(level, 2)
        local clues, match = 0, true
        for i = 1, 81 do
            if puz[i] ~= 0 then clues = clues + 1; if puz[i] ~= sol[i] then match = false end end
        end
        local tag = E.SUDOKU_LEVELS[level].name .. " #" .. n
        check(validSolution(sol), tag .. ": the solution is a valid sudoku")
        check(match, tag .. ": every clue agrees with the solution")
        check(E.countSolutions(puz, 2) == 1, tag .. ": exactly one solution")
        check(clues >= 17 and clues <= 81, tag .. ": " .. clues .. " clues")
        if ok then achieved = achieved + 1 end
    end
end
print(string.format("%d of %d puzzles met their level's technique target", achieved, per * #E.SUDOKU_LEVELS))
check(achieved >= per * #E.SUDOKU_LEVELS * 0.6, "most puzzles meet their level")
-- an easy puzzle is solvable by naked singles alone
local p1 = E.generate(1, 2)
check((E.logicSolve(p1, 1)), "Easy: naked singles are enough")
print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
