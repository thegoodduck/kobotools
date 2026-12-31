-- Kakuro generator and solver check.   luajit apps/kt_kakuro.koplugin/test.lua
-- 1. The new solver counts the same solutions as the old plain search wherever that finishes.
-- 2. Hundreds of generated puzzles per size: valid layout and fill, clue sums match, exactly one
--    solution (new solver; the old search too where it finishes), solvable by logic alone.
-- Prints generation times (average / 90th percentile / worst). KT_KK_N=seeds per size (default 300).
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
local E = dofile(dir .. "/../../tools/lib/engine.lua")(dir .. "/app.lua",
    { "genLayout", "buildRuns", "fillDigits", "countSolutions", "newSolver", "generatePuzzle" })
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

-- the solution counter as it was before round 32 (copied unchanged), kept as the reference
-- count solutions of the clue puzzle (up to `limit`; gives up after `cap` nodes -> returns count, false)
local function oldCount(n, white, runs, cellH, cellV, limit, cap, outs)
    local M = n + 1
    local order = {}
    for i = 1, M * M do if white[i] == 1 then order[#order + 1] = i end end
    for _, r in ipairs(runs) do r.used, r.cur, r.left = {}, 0, #r.cells end
    local count, nodes, aborted = 0, 0, false
    local cur = {}
    local function okRun(r, d)
        if r.used[d] then return false end
        local rem = r.sum - r.cur - d
        local k = r.left - 1
        if k == 0 then return rem == 0 end
        return rem >= k * (k + 1) / 2 and rem <= 9 * k - k * (k - 1) / 2
    end
    local function rec(pos)
        if aborted or count >= limit then return end
        if pos > #order then
            count = count + 1
            if outs then
                local sl = {}
                for _, ci in ipairs(order) do sl[ci] = cur[ci] end
                outs[#outs + 1] = sl
            end
            return
        end
        nodes = nodes + 1
        if nodes > cap then aborted = true return end
        local i = order[pos]
        local h, v = cellH[i], cellV[i]
        for d = 1, 9 do
            if okRun(h, d) and okRun(v, d) then
                h.used[d], v.used[d] = true, true
                cur[i] = d
                h.cur, v.cur = h.cur + d, v.cur + d
                h.left, v.left = h.left - 1, v.left - 1
                rec(pos + 1)
                h.used[d], v.used[d] = nil, nil
                h.cur, v.cur = h.cur - d, v.cur - d
                h.left, v.left = h.left + 1, v.left + 1
                if aborted or count >= limit then break end
            end
        end
    end
    rec(1)
    for _, r in ipairs(runs) do r.used, r.cur, r.left = nil, nil, nil end
    return count, not aborted
end


-- 1. random layouts and fills (mostly with several solutions): both counters agree
math.randomseed(7)
local agree, skipped = 0, 0
for t = 1, 150 do
    local n = t % 2 == 0 and 6 or 8
    local white = E.genLayout(n)
    local runs, cH, cV = E.buildRuns(n, white)
    local sol = E.fillDigits(n, white, runs, cH, cV)
    if sol then
        local c1, d1 = E.countSolutions(n, white, runs, cH, cV, 2, 30000)
        local c2, d2 = oldCount(n, white, runs, cH, cV, 2, 30000)
        check(d1, "new solver finishes (#" .. t .. ")")
        if d2 then
            agree = agree + 1
            check(c1 == c2, "#" .. t .. ": new count " .. c1 .. " = old count " .. c2)
        else skipped = skipped + 1 end
        local outs = {}
        E.countSolutions(n, white, runs, cH, cV, 5, 30000, outs)
        for k, o in ipairs(outs) do
            for _, r in ipairs(runs) do
                local s, seen, ok = 0, {}, true
                for _, ci in ipairs(r.cells) do s = s + o[ci]; if seen[o[ci]] then ok = false end; seen[o[ci]] = true end
                check(ok and s == r.sum, "#" .. t .. ": solution " .. k .. " fits every run")
            end
        end
    end
end
print(string.format("solver vs old: %d fills compared, %d where the old search gave up", agree, skipped))

-- 2. generated puzzles
local N = tonumber(os.getenv("KT_KK_N") or "") or 300
for _, n in ipairs({ 6, 8 }) do
    local M = n + 1
    local ts, whites, uniq, oldChecked = {}, 0, 0, 0
    for seed = 1, N do
        math.randomseed(seed)
        local t0 = os.clock()
        local p = E.generatePuzzle(n, 1.2)
        ts[seed] = os.clock() - t0
        local tag = n .. "x" .. n .. " seed " .. seed
        check(p and p.unique, tag .. ": unique puzzle")
        if p then
            local white, sol = p.white, p.sol
            local w = 0
            for i = 1, M * M do
                local r, c = math.floor((i - 1) / M), (i - 1) % M
                if white[i] == 1 then
                    w = w + 1
                    check(r >= 1 and c >= 1 and sol[i] >= 1 and sol[i] <= 9, tag .. ": white cell " .. i .. " has a digit")
                end
            end
            whites = whites + w
            check(w >= math.floor(n * n * 0.5), tag .. ": " .. w .. " white cells")
            local runs, cH, cV = E.buildRuns(n, white)
            for _, r in ipairs(runs) do
                local s, seen, ok = 0, {}, true
                for _, ci in ipairs(r.cells) do s = s + sol[ci]; if seen[sol[ci]] then ok = false end; seen[sol[ci]] = true end
                r.sum = s
                check(ok, tag .. ": no repeated digit in a run")
                check(#r.cells >= 2 and #r.cells <= 6, tag .. ": run length " .. #r.cells)
            end
            for i = 1, M * M do
                if white[i] == 1 then check(cH[i] and cV[i], tag .. ": cell " .. i .. " is in an across and a down run") end
            end
            -- connected
            local start
            for i = 1, M * M do if white[i] == 1 then start = i; break end end
            local seen, q, cnt = { [start] = true }, { start }, 0
            while #q > 0 do
                local x = table.remove(q); cnt = cnt + 1
                for _, y in ipairs({ x - 1, x + 1, x - M, x + M }) do
                    if white[y] == 1 and not seen[y] then seen[y] = true; q[#q + 1] = y end
                end
            end
            check(cnt == w, tag .. ": white cells connected")
            local outs = {}
            local c, done = E.countSolutions(n, white, runs, cH, cV, 2, 100000, outs)
            check(c == 1 and done, tag .. ": exactly one solution")
            local same = outs[1] ~= nil
            for i = 1, M * M do if white[i] == 1 and outs[1] and outs[1][i] ~= sol[i] then same = false end end
            check(same, tag .. ": and it is the stored one")
            local open = E.newSolver(n, white, runs).logic()
            check(open and #open == 0, tag .. ": logic alone solves it")
            if n == 6 or seed <= 30 then
                local c2, d2 = oldCount(n, white, runs, cH, cV, 2, 200000)
                if d2 then oldChecked = oldChecked + 1; check(c2 == 1, tag .. ": the old search also finds one solution") end
            end
            if p.unique then uniq = uniq + 1 end
        end
    end
    table.sort(ts)
    local sum = 0
    for _, t in ipairs(ts) do sum = sum + t end
    print(string.format("%dx%d: %d puzzles, %d unique, %.1f white cells on average; old search agreed on %d", n, n, N, uniq, whites / N, oldChecked))
    print(string.format("%dx%d: generation average %.0f ms, 90%% under %.0f ms, worst %.0f ms", n, n,
        sum / N * 1000, ts[math.ceil(N * 0.9)] * 1000, ts[N] * 1000))
end

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
