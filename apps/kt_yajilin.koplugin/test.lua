-- Yajilin: every generated puzzle has exactly one answer, the stored one (counted by an independent solver:
-- first the shading, then the loops through the rest), and the clues and the stored loop follow the rules.
-- Run: luajit apps/kt_yajilin.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_yajilin.koplugin/engine.lua")

local DR, DC = { -1, 0, 1, 0 }, { 0, 1, 0, -1 } -- up, right, down, left (the clue directions)
local function nbrs(N, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local t = {}
    if r > 0 then t[#t + 1] = i - N end
    if c < N - 1 then t[#t + 1] = i + 1 end
    if r < N - 1 then t[#t + 1] = i + N end
    if c > 0 then t[#t + 1] = i - 1 end
    return t
end
-- squares counted by a clue: from it to the edge in its direction
local function rayOf(N, i, d)
    local r, c = math.floor((i - 1) / N) + DR[d], (i - 1) % N + DC[d]
    local t = {}
    while r >= 0 and r < N and c >= 0 and c < N do t[#t + 1] = r * N + c + 1; r, c = r + DR[d], c + DC[d] end
    return t
end
-- loops through exactly the squares in `on`: directed walks from the first one, each loop found twice
local function loops(N, on, limit, keep)
    local start, total = nil, 0
    for i = 1, N * N do if on[i] then total = total + 1; start = start or i end end
    if not start or total < 4 then return 0 end
    local seen, path, found, first = { [start] = true }, { start }, 0, nil
    local function free(j) return on[j] and not seen[j] end
    local function rec(i, len)
        if found >= limit then return end
        for _, j in ipairs(nbrs(N, i)) do
            if j == start and len == total and len > 2 then
                found = found + 1
                if keep and not first then first = {} for k, x in ipairs(path) do first[k] = x end end
            elseif free(j) then
                -- every unvisited square still needs two ways in or out
                seen[j] = true; path[#path + 1] = j
                local ok = true
                for _, k in ipairs(nbrs(N, j)) do
                    if free(k) then
                        local ways = 0
                        for _, m in ipairs(nbrs(N, k)) do if free(m) or m == j or m == start then ways = ways + 1 end end
                        if ways < 2 then ok = false break end
                    end
                end
                if ok then rec(j, len + 1) end
                seen[j] = nil; path[#path] = nil
            end
            if found >= limit then return end
        end
    end
    rec(start, 1)
    return found, first
end
-- independent count: shade squares in reading order (never two side by side, clue squares never), with each
-- clue's count checked once its last square is set and every loop square keeping two possible neighbours;
-- then count the loops through the unshaded non-clue squares. Returns answers, shading, loop path of the first.
local function count(P, limit)
    local N, clue = P.N, P.clue
    local sh = {}
    local lastOf = {}
    for i, q in pairs(clue) do
        local ray = rayOf(N, i, q.d)
        local last = ray[#ray] or i
        for _, j in ipairs(ray) do if j > last then last = j end end
        lastOf[last] = lastOf[last] or {}
        table.insert(lastOf[last], { ray, q.n })
    end
    local function loopSq(j) return not clue[j] and sh[j] == false end
    local function twoWays(j) -- a loop square whose neighbours are all set has two loop neighbours?
        if not loopSq(j) then return true end
        local ways, unknown = 0, false
        for _, k in ipairs(nbrs(N, j)) do
            if sh[k] == nil and not clue[k] then unknown = true elseif loopSq(k) then ways = ways + 1 end
        end
        return unknown or ways >= 2
    end
    local found, first = 0, nil
    local function rec(i)
        if found >= limit then return end
        if i > N * N then
            local on = {}
            for k = 1, N * N do on[k] = loopSq(k) end
            local m, path = loops(N, on, 2 * (limit - found), not first)
            local cyc = m / 2
            if cyc > 0 and not first then first = { shade = {}, path = path } for k = 1, N * N do first.shade[k] = sh[k] and 1 or 0 end end
            found = found + cyc
            return
        end
        local opts = clue[i] and { false } or { true, false }
        for _, v in ipairs(opts) do
            sh[i] = v
            local ok = true
            if v and ((i > N and sh[i - N]) or ((i - 1) % N > 0 and sh[i - 1])) then ok = false end
            if ok then
                for _, q in ipairs(lastOf[i] or {}) do
                    local m = 0
                    for _, j in ipairs(q[1]) do if sh[j] then m = m + 1 end end
                    if m ~= q[2] then ok = false end
                end
            end
            if ok and i > N and not twoWays(i - N) then ok = false end
            if ok and (i - 1) % N > 0 and not twoWays(i - 1) then ok = false end
            if ok and (i == N * N) then for k = N * (N - 1) + 1, N * N do if not twoWays(k) then ok = false end end end
            if ok then rec(i + 1) end
            sh[i] = nil
            if found >= limit then return end
        end
    end
    rec(1)
    return found, first
end

local t0 = os.clock()
math.randomseed(17)
for _, L in ipairs({ { 6, 60 }, { 7, 15 }, { 8, 3 } }) do
    local N, runs, good, clues, retries = L[1], L[2], 0, 0, 0
    for _ = 1, runs do
        -- like the app: up to 20 tries (a try gives nothing when its loop can't be made unique)
        local P
        for _ = 1, 20 do P = E.generate(N) if P then break end retries = retries + 1 end
        local ok = P ~= nil
        if ok then
            -- clues read the stored shading; no two shaded squares touch; the stored loop covers the rest
            for i, q in pairs(P.clue) do
                clues = clues + 1
                local m = 0
                for _, j in ipairs(rayOf(N, i, q.d)) do if P.shade[j] == 1 then m = m + 1 end end
                if m ~= q.n or P.shade[i] == 1 then ok = false end
            end
            local on = {}
            for i = 1, N * N do
                on[i] = not P.clue[i] and P.shade[i] == 0
                if P.shade[i] == 1 and (i > N and P.shade[i - N] == 1 or (i - 1) % N > 0 and P.shade[i - 1] == 1) then ok = false end
            end
            local m, s = count(P, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            if s then
                for i = 1, N * N do if s.shade[i] ~= P.shade[i] then ok = false end end
                -- the loop's edges as h / v
                local h, v = {}, {}
                for k = 1, #s.path do
                    local a, b = s.path[k], s.path[k % #s.path + 1]
                    if a > b then a, b = b, a end
                    if b == a + 1 then h[a] = 1 else v[a] = 1 end
                end
                for i = 1, N * N do if (h[i] or 0) ~= P.h[i] or (v[i] or 0) ~= P.v[i] then ok = false end end
            else ok = false end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: clues fit, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f clues per puzzle, %d empty tries", N, N, clues / runs, retries))
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
