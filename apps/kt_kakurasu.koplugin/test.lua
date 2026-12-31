-- Kakurasu: every generated puzzle has exactly one answer (counted by an independent cell-by-cell solver),
-- and the win check accepts the answer and rejects near-misses. Run: luajit apps/kt_kakurasu.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_kakurasu.koplugin/app.lua", { "kakSums", "kakCount", "kakGenerate", "kakMatches" })

-- independent count: decide cells in reading order, keeping every row and column total reachable
local function count(N, rs, cs, limit)
    local rl, cl, found = {}, {}, 0
    for i = 1, N do rl[i], cl[i] = rs[i], cs[i] end
    -- most a row can still gain from columns c..N, a column from rows r..N
    local tail = {}
    for k = 1, N + 1 do local s = 0 for j = k, N do s = s + j end tail[k] = s end
    local function rec(k)
        if found >= limit then return end
        if k > N * N then found = found + 1 return end
        local r, c = math.floor((k - 1) / N) + 1, (k - 1) % N + 1
        for v = 0, 1 do
            local nr, nc = rl[r] - v * c, cl[c] - v * r
            -- after this cell, row r can still gain tail[c+1], column c tail[r+1]
            if nr >= 0 and nc >= 0 and nr <= tail[c + 1] and nc <= tail[r + 1]
                and (c < N or nr == 0) and (r < N or nc == 0) then
                rl[r], cl[c] = nr, nc
                rec(k + 1)
                rl[r], cl[c] = rl[r] + v * c, cl[c] + v * r
            end
        end
    end
    rec(1)
    return found
end

local t0 = os.clock()
math.randomseed(7)
-- the two counters agree on random shadings (unique or not)
local agree, nonu = 0, 0
for N = 3, 7 do for _ = 1, 60 do
    local sol = {}
    for r = 1, N do sol[r] = {} for c = 1, N do sol[r][c] = math.random() < 0.45 end end
    local rs, cs = E.kakSums(N, sol)
    local a, b = E.kakCount(N, rs, cs, 2), count(N, rs, cs, 2)
    if a == b then agree = agree + 1 end
    if b > 1 then nonu = nonu + 1 end
end end
check(agree == 300, "app and test counters agree on 300 random shadings (" .. agree .. ")")
check(nonu > 0, "random shadings are often not unique (" .. nonu .. " of 300), so the generator must check")

-- generated puzzles: sizes as the levels use them (4..8), 200 each (8x8: 60, it is slower)
for N = 4, 8 do
    local runs = N == 8 and 60 or 200
    local good = 0
    for _ = 1, runs do
        local sol, uniq = E.kakGenerate(N)
        local rs, cs = E.kakSums(N, sol)
        if uniq and count(N, rs, cs, 2) == 1 then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " generated puzzles have exactly one answer")
end

-- win check: the answer wins (marks count as empty), any one-cell change loses
for N = 4, 6 do
    local sol = E.kakGenerate(N)
    local g = {}
    for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = sol[r][c] and 1 or 2 end end
    check(E.kakMatches(N, sol, g), N .. "x" .. N .. ": the answer (with dots on white) is accepted")
    local rejected = true
    for r = 1, N do for c = 1, N do
        local keep = g[r][c]
        g[r][c] = keep == 1 and 0 or 1
        if E.kakMatches(N, sol, g) then rejected = false end
        g[r][c] = keep
    end end
    check(rejected, N .. "x" .. N .. ": every one-cell change is rejected")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
