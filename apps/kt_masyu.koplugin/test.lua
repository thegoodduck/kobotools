-- Masyu: every generated puzzle has exactly one loop (counted by an independent solver), the maker finds one
-- in time even on a much slower machine, and the app's win check follows the rules.
-- Run: luajit apps/kt_masyu.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
-- the engine part of app.lua reads these as globals
K = { shuffle = function(t) for i = #t, 2, -1 do local j = math.random(i) t[i], t[j] = t[j], t[i] end end }
local M = dofile("tools/lib/engine.lua")("apps/kt_masyu.koplugin/app.lua", { "makePuzzle", "countSolutions", "checkSolved" })

-- independent count. Edges: H[r][c] joins cell (r,c) to (r,c+1), V[r][c] joins (r,c) to (r+1,c).
-- Each cell, in reading order, picks its right and down edges so that it has 0 or 2 edges; joining two
-- ends of the same piece closes the loop, after which nothing new may start. A pearl is checked once its
-- neighbours are settled: black = turns there and goes straight through the next cell on both sides;
-- white = straight there and turns in at least one of the two next cells.
local function count(Nn, P, limit)
    local H, V = {}, {}
    for r = 1, Nn do H[r], V[r] = {}, {} end
    local function deg(r, c)
        return ((c > 1 and H[r][c - 1]) and 1 or 0) + ((c < Nn and H[r][c]) and 1 or 0)
            + ((r > 1 and V[r - 1][c]) and 1 or 0) + ((r < Nn and V[r][c]) and 1 or 0)
    end
    local function straight(r, c)
        return ((c > 1 and H[r][c - 1]) and (c < Nn and H[r][c])) or ((r > 1 and V[r - 1][c]) and (r < Nn and V[r][c]))
    end
    local function legs(r, c) -- the two neighbours the loop goes to from (r, c)
        local t = {}
        if c > 1 and H[r][c - 1] then t[#t + 1] = { r, c - 1 } end
        if c < Nn and H[r][c] then t[#t + 1] = { r, c + 1 } end
        if r > 1 and V[r - 1][c] then t[#t + 1] = { r - 1, c } end
        if r < Nn and V[r][c] then t[#t + 1] = { r + 1, c } end
        return t
    end
    local function pearlOK(r, c)
        local p = P[r][c]
        if deg(r, c) ~= 2 then return false end
        local L = legs(r, c)
        if p == "b" then
            if straight(r, c) then return false end
            for _, q in ipairs(L) do if not straight(q[1], q[2]) then return false end end
        else
            if not straight(r, c) then return false end
            if straight(L[1][1], L[1][2]) and straight(L[2][1], L[2][2]) then return false end
        end
        return true
    end
    -- a pearl is checked once it and its four neighbours have all chosen their edges
    local checkAt = {}
    for r = 1, Nn do for c = 1, Nn do
        if P[r][c] then
            local last = (r < Nn) and (r * Nn + c) or ((r - 1) * Nn + math.min(c + 1, Nn))
            checkAt[last] = checkAt[last] or {}
            table.insert(checkAt[last], { r, c })
        end
    end end
    local piece = {}
    local function root(x) while piece[x] do x = piece[x] end return x end
    local found, closed, loop = 0, false, nil
    local function rec(i)
        if found >= limit then return end
        if i > Nn * Nn then
            if closed then
                found = found + 1
                -- the first loop, as the app's h / v (1 = line)
                if not loop then
                    loop = { h = {}, v = {} }
                    for r = 1, Nn do
                        loop.h[r], loop.v[r] = {}, {}
                        for c = 1, Nn do loop.h[r][c] = H[r][c] and 1 or nil; loop.v[r][c] = V[r][c] and 1 or nil end
                    end
                end
            end
            return
        end
        local r, c = math.floor((i - 1) / Nn) + 1, (i - 1) % Nn + 1
        local have = ((c > 1 and H[r][c - 1]) and 1 or 0) + ((r > 1 and V[r - 1][c]) and 1 or 0)
        for e = 0, (c < Nn) and 1 or 0 do
            for s = 0, (r < Nn) and 1 or 0 do
                local d = have + e + s
                local p = P[r][c]
                local ok = (d == 0 or d == 2) and not (closed and e + s > 0)
                if ok and p and d ~= 2 then ok = false end
                if ok and p and d == 2 then
                    local w = c > 1 and H[r][c - 1]
                    local u = r > 1 and V[r - 1][c]
                    local isStraight = (w and e == 1) or (u and s == 1)
                    if (p == "b") == (isStraight and true or false) then ok = false end
                end
                if ok then
                    local undo, closes = {}, false
                    local function join(a, b)
                        local x, y = root(a), root(b)
                        if x == y then if closes then return false end closes = true return true end
                        piece[x] = y; undo[#undo + 1] = x
                        return true
                    end
                    if e == 1 and not join(i, i + 1) then ok = false end
                    if ok and s == 1 and not join(i, i + Nn) then ok = false end
                    if ok then
                        H[r][c], V[r][c] = e == 1 or nil, s == 1 or nil
                        local was = closed
                        if closes then closed = true end
                        local fine = true
                        for _, q in ipairs(checkAt[i] or {}) do if not pearlOK(q[1], q[2]) then fine = false end end
                        if fine then rec(i + 1) end
                        closed = was
                        H[r][c], V[r][c] = nil, nil
                    end
                    for k = #undo, 1, -1 do piece[undo[k]] = nil end
                end
                if found >= limit then return end
            end
        end
    end
    rec(1)
    return found, loop
end

local t0 = os.clock()
math.randomseed(14)
local real = os.clock
for _, L in ipairs({ { 6, 60 }, { 7, 30 }, { 8, 14 } }) do
    N, level = L[1], L[1] - 5
    local runs, good, inTime, pearlsN, worst = L[2], 0, 0, 0, 0
    for k = 1, runs do
        -- every other puzzle as if on a machine 10 times slower than this one
        local slow = k % 2 == 0 and 10 or 1
        os.clock = function() return real() * slow end
        local a = real()
        local P, unique = M.makePuzzle()
        os.clock = real
        worst = math.max(worst, real() - a)
        if unique then inTime = inTime + 1 end
        for r = 1, N do for c = 1, N do if P[r][c] then pearlsN = pearlsN + 1 end end end
        local m = count(N, P, 2)
        if m == 1 then good = good + 1 else print(N .. "x" .. N .. ": " .. m .. " loops") end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles have exactly one loop (half made at a tenth of this machine's speed)")
    check(inTime == runs, N .. "x" .. N .. ": the maker reported a unique puzzle " .. inTime .. "/" .. runs .. " times")
    print(string.format("  %dx%d: %.1f pearls per puzzle, slowest %.2f s here", N, N, pearlsN / runs, worst))
end

-- the counters agree on puzzles with half their pearls taken away (mostly several loops then)
do
    N, level = 6, 1
    local agree, multi = 0, 0
    for _ = 1, 30 do
        local P = M.makePuzzle()
        for r = 1, N do for c = 1, N do if P[r][c] and math.random() < 0.5 then P[r][c] = nil end end end
        local a, b = M.countSolutions(P, 2, 1e7), count(N, P, 2)
        if a == b then agree = agree + 1 end
        if b > 1 then multi = multi + 1 end
    end
    check(agree == 30, "app and test counters agree on 30 loosened 6x6 puzzles (" .. agree .. ", " .. multi .. " with several loops)")
end

-- the win check, on the answer of a made puzzle and on near-misses
N, level = 6, 1
for t = 1, 5 do
    pearls = M.makePuzzle()
    local m, loop = count(N, pearls, 1)
    local found = loop and { loop.h, loop.v }
    h, v = found[1], found[2]
    check(M.checkSolved(), "6x6 #" .. t .. ": the app's win check accepts the loop")
    do
        -- every single edge taken away or added breaks it
        local rejected = true
        for r = 1, N do for c = 1, N do
            for _, t2 in ipairs({ h, v }) do
                if (t2 == h and c < N) or (t2 == v and r < N) then
                    local keep = t2[r][c]
                    if keep then t2[r][c] = nil else t2[r][c] = 1 end
                    if M.checkSolved() then rejected = false end
                    t2[r][c] = keep
                end
            end
        end end
        check(rejected, "6x6 #" .. t .. ": adding or taking away any one line is rejected")
        -- "no line" marks (2) don't count as lines
        local marked = false
        for r = 1, N do for c = 1, N - 1 do if not h[r][c] and not marked then h[r][c] = 2; marked = { r, c } end end end
        check(M.checkSolved(), "6x6 #" .. t .. ": a 'no line' mark is ignored")
        h[marked[1]][marked[2]] = nil
    end
end
-- a black pearl whose legs turn again at once is wrong; two separate loops are not one loop
do
    N, level = 6, 1
    pearls = {}
    for r = 1, N do pearls[r] = {} end
    h, v = {}, {}
    for r = 1, N do h[r], v[r] = {}, {} end
    local function square(r, c) h[r][c] = 1; h[r + 1][c] = 1; v[r][c] = 1; v[r][c + 1] = 1 end
    square(1, 1)
    pearls[1][1] = "b"
    check(not M.checkSolved(), "a 2x2 loop is not enough for a black pearl (its legs don't go straight on)")
    pearls[1][1] = nil
    check(M.checkSolved(), "a plain loop with no pearls passes")
    square(4, 4)
    check(not M.checkSolved(), "two separate loops are rejected")
end
os.clock = real
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
