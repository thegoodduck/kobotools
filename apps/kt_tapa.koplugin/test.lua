-- Tapa: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- row-by-row solver with its own ring reader), and every clue reads the stored answer correctly.
-- Run: luajit apps/kt_tapa.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_tapa.koplugin/engine.lua")

-- the eight neighbours, going round clockwise from the top-left
local ROUND = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 }, { 1, 0 }, { 1, -1 }, { 0, -1 } }
-- the clue a cell shows: lengths of the shaded runs round it, sorted ("0" for none)
local function reads(N, g, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local ring = {}
    for k = 1, 8 do
        local rr, cc = r + ROUND[k][1], c + ROUND[k][2]
        ring[k] = rr >= 0 and rr < N and cc >= 0 and cc < N and g[rr * N + cc + 1] == 1
    end
    local all, runs = true, {}
    for k = 1, 8 do if not ring[k] then all = false end end
    if all then return "8" end
    -- start right after an unshaded spot, walk once round
    local s = 1
    while ring[s] do s = s + 1 end
    local len = 0
    for d = 1, 8 do
        local k = (s + d - 1) % 8 + 1
        if ring[k] then len = len + 1 elseif len > 0 then runs[#runs + 1] = len; len = 0 end
    end
    if len > 0 then runs[#runs + 1] = len end
    if #runs == 0 then return "0" end
    table.sort(runs)
    return table.concat(runs, ",")
end
local function key(list) local t = {} for i, v in ipairs(list) do t[i] = v end table.sort(t) return table.concat(t, ",") end
local function oneGroup(N, g)
    local start, total = nil, 0
    for i = 1, N * N do if g[i] == 1 then total = total + 1; start = start or i end end
    if total == 0 then return true end
    local seen, stack, m = { [start] = true }, { start }, 0
    while #stack > 0 do
        local i = table.remove(stack); m = m + 1
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        for _, j in ipairs({ r > 0 and i - N, r < N - 1 and i + N, c > 0 and i - 1, c < N - 1 and i + 1 }) do
            if j and g[j] == 1 and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
        end
    end
    return m == total
end
-- shaded pieces in rows 0..row cut off from that row, while other pieces exist?
local function cutOff(N, g, row)
    local seen, pieces, closed = {}, 0, false
    for s = 1, (row + 1) * N do
        if g[s] == 1 and not seen[s] then
            pieces = pieces + 1
            local stack, touch = { s }, false
            seen[s] = true
            while #stack > 0 do
                local i = table.remove(stack)
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                if r == row then touch = true end
                for _, j in ipairs({ r > 0 and i - N, r < row and i + N, c > 0 and i - 1, c < N - 1 and i + 1 }) do
                    if j and g[j] == 1 and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                end
            end
            if not touch then closed = true end
        end
    end
    return closed and pieces > 1
end
-- independent count: cells in reading order (clue cells stay unshaded); a clue is checked once the last
-- cell of its ring is set; no 2×2; shaded pieces may not be cut off; all one group at the end
local function count(N, clues, limit)
    local g = {}
    local lastOf = {} -- cell -> clues whose ring is complete once this cell is set
    for i, list in pairs(clues) do
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local last = i
        for k = 1, 8 do
            local rr, cc = r + ROUND[k][1], c + ROUND[k][2]
            if rr >= 0 and rr < N and cc >= 0 and cc < N then last = math.max(last, rr * N + cc + 1) end
        end
        lastOf[last] = lastOf[last] or {}
        table.insert(lastOf[last], { i, key(list) })
    end
    -- and every clue's total: shaded so far may not pass it, nor fall short with the unset cells added
    local near = {}
    for i, list in pairs(clues) do
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local total = 0
        for _, x in ipairs(list) do total = total + x end
        local ring = {}
        for k = 1, 8 do
            local rr, cc = r + ROUND[k][1], c + ROUND[k][2]
            if rr >= 0 and rr < N and cc >= 0 and cc < N then
                local j = rr * N + cc + 1
                ring[#ring + 1] = j
                near[j] = near[j] or {}
                table.insert(near[j], { total = total, ring = ring })
            end
        end
    end
    local function sumsOK(i)
        for _, q in ipairs(near[i] or {}) do
            local on, open = 0, 0
            for _, j in ipairs(q.ring) do if g[j] == 1 then on = on + 1 elseif g[j] == nil then open = open + 1 end end
            if on > q.total or on + open < q.total then return false end
        end
        return true
    end
    local found, sol = 0, nil
    local function rec(i)
        if found >= limit then return end
        if i > N * N then
            if not oneGroup(N, g) then return end
            found = found + 1
            sol = {}
            for k = 1, N * N do sol[k] = g[k] end
            return
        end
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        for v = 1, 0, -1 do
            if not (clues[i] and v == 1) then
                g[i] = v
                local ok = true
                if v == 1 and r > 0 and c > 0 and g[i - 1] == 1 and g[i - N] == 1 and g[i - N - 1] == 1 then ok = false end
                if ok and not sumsOK(i) then ok = false end
                if ok then for _, q in ipairs(lastOf[i] or {}) do if reads(N, g, q[1]) ~= q[2] then ok = false break end end end
                if ok and c == N - 1 and r < N - 1 and cutOff(N, g, r) then ok = false end
                if ok then rec(i + 1) end
                g[i] = nil
                if found >= limit then return end
            end
        end
    end
    rec(1)
    return found, sol
end

local t0 = os.clock()
math.randomseed(8)
-- the app's ring reader matches the test's on random grids
do
    local same = true
    for _ = 1, 200 do
        local N = 5
        local g = {}
        for i = 1, N * N do g[i] = math.random(2) - 1 end
        for i = 1, N * N do if key(E.clueOf(N, g, i)) ~= reads(N, g, i) then same = false end end
    end
    check(same, "the app's clue reader matches the test's on 200 random 5x5 grids")
end
for _, L in ipairs({ { 6, 100 }, { 7, 50 }, { 8, 20 }, { 10, 4 } }) do
    local N, runs, good, nclues = L[1], L[2], 0, 0
    for _ = 1, runs do
        local clues, sol = E.generate(N)
        local ok = clues ~= nil
        if ok then
            for i, list in pairs(clues) do
                nclues = nclues + 1
                if sol[i] ~= 0 or key(list) ~= reads(N, sol, i) then ok = false end
            end
            local blocks = #E.blocks(N, sol) == 0 and oneGroup(N, sol)
            if not blocks then ok = false end
            local m, s = count(N, clues, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= sol[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: clues read the answer, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f clues per puzzle", N, N, nclues / runs))
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
