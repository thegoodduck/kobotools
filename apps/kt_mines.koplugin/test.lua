-- Minesweeper rules check: the first tap is always safe and boards can be cleared by logic
-- alone (no guessing).   luajit apps/kt_mines.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
local E = dofile(dir .. "/../../tools/lib/engine.lua")(dir .. "/app.lua",
    { "DIFFS", "newField", "placeMines", "solvable", "openCell", "neighbors", "checkWin" })
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end
math.randomseed(5)

local per = tonumber(os.getenv("KT_MINES_N") or "") or 40
for di, d in ipairs(E.DIFFS) do
    local ng, slow = 0, 0
    for g = 1, per do
        local F = E.newField(d)
        local safe = math.random(F.n)
        local t0 = os.clock()
        E.placeMines(F, safe, true, 0.4)
        if os.clock() - t0 > 0.45 then slow = slow + 1 end
        local m = 0
        for i = 1, F.n do if F.mine[i] then m = m + 1 end end
        check(m == d.mines, d.name .. " #" .. g .. ": " .. m .. " mines")
        check(not F.mine[safe], d.name .. " #" .. g .. ": the first tap is safe")
        local around = true
        for _, j in ipairs(E.neighbors(F, safe)) do if F.mine[j] then around = false end end
        check(around, d.name .. " #" .. g .. ": and so are its neighbours")
        if F.no_guess then
            ng = ng + 1
            check(E.solvable(F, safe), d.name .. " #" .. g .. ": marked no-guess and solvable")
        end
        -- play it out with the real open function: opening every safe cell wins
        E.openCell(F, safe)
        for i = 1, F.n do if not F.mine[i] then E.openCell(F, i) end end
        E.checkWin(F)
        check(F.won and not F.hit, d.name .. " #" .. g .. ": opening every safe cell wins")
    end
    print(string.format("%s: %d of %d boards need no guessing, %d slow", d.name, ng, per, slow))
    check(ng >= per * 0.9, d.name .. ": nearly every board needs no guessing (" .. ng .. ")")
    check(slow == 0, d.name .. ": boards come in under half a second")
end

-- the solver itself: a board that needs a guess is refused
local F = E.newField({ cols = 2, rows = 2, mines = 2, name = "tiny" })
F.mine = { false, true, true, false } -- open 1: shows 2; cells 2 and 3 mines, 4 safe but... 4 sees 2 mines too
local adj = {}
for i = 1, 4 do local c = 0 for _, j in ipairs(E.neighbors(F, i)) do if F.mine[j] then c = c + 1 end end F.adj[i] = c end
check(E.solvable(F, 1) == false, "a board that needs a guess is refused (2 mines among 3 hidden squares)")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
