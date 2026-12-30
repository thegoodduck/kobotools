-- Futoshiki: every generated puzzle has exactly one answer (counted by an independent solver), and the
-- win check follows the rules. Run: luajit apps/kt_futoshiki.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_futoshiki.koplugin/app.lua", { "futLatin", "futCount", "futMake", "futDone" })

-- independent count: cells in reading order, used-number sets per row and column, signs checked
-- against the cell to the left and above once both are known (and right/below only when given)
local function count(N, g, hs, vs, limit)
    local a, rowU, colU, found = {}, {}, {}, 0
    for i = 1, N do rowU[i], colU[i] = {}, {} end
    for r = 1, N do a[r] = {} for c = 1, N do
        local v = g[r][c]
        a[r][c] = v
        if v > 0 then
            if rowU[r][v] or colU[c][v] then return 0 end
            rowU[r][v], colU[c][v] = true, true
        end
    end end
    local function ok(sign, x, y) return not sign or (sign == 1 and x < y) or (sign == 2 and x > y) end
    local function rec(k)
        if found >= limit then return end
        if k > N * N then found = found + 1 return end
        local r, c = math.floor((k - 1) / N) + 1, (k - 1) % N + 1
        local fixed = g[r][c] > 0
        for v = 1, N do
            if (fixed and v == g[r][c]) or (not fixed and not rowU[r][v] and not colU[c][v]) then
                local good = (c == 1 or ok(hs[r][c - 1], a[r][c - 1], v)) and (r == 1 or ok(vs[r - 1][c], a[r - 1][c], v))
                    and (c == N or g[r][c + 1] == 0 or ok(hs[r][c], v, g[r][c + 1]))
                    and (r == N or g[r + 1][c] == 0 or ok(vs[r][c], v, g[r + 1][c]))
                if good then
                    if not fixed then rowU[r][v], colU[c][v] = true, true end
                    a[r][c] = v
                    rec(k + 1)
                    a[r][c] = g[r][c]
                    if not fixed then rowU[r][v], colU[c][v] = nil, nil end
                end
            end
        end
    end
    rec(1)
    return found
end

local t0 = os.clock()
math.randomseed(11)
for N = 4, 7 do
    local runs = ({ 200, 200, 100, 30 })[N - 3]
    local good, givens, agree = 0, 0, 0
    for _ = 1, runs do
        local sol, g, given, hs, vs = E.futMake(N)
        local ok = count(N, g, hs, vs, 2) == 1
        -- the answer fits its givens and signs
        for r = 1, N do for c = 1, N do if g[r][c] > 0 and g[r][c] ~= sol[r][c] then ok = false end if given[r][c] then givens = givens + 1 end end end
        if not E.futDone(N, sol, hs, vs) then ok = false end
        if ok then good = good + 1 end
        if E.futCount(N, g, hs, vs, 2) == count(N, g, hs, vs, 2) then agree = agree + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " generated puzzles have exactly one answer")
    check(agree == runs, N .. "x" .. N .. ": app and test counters agree")
    print(string.format("%dx%d: %.1f givens on average", N, N, givens / runs))
end

-- the old way (random signs and givens, no check) often had several answers: the counters agree on that too
local multi = 0
for _ = 1, 50 do
    local N = 5
    local sol = E.futLatin(N)
    local hs, vs, g = {}, {}, {}
    for r = 1, N do hs[r], vs[r], g[r] = {}, {}, {} for c = 1, N do
        g[r][c] = 0
        if c < N and math.random() < 0.35 then hs[r][c] = sol[r][c] < sol[r][c + 1] and 1 or 2 end
        if r < N and math.random() < 0.35 then vs[r][c] = sol[r][c] < sol[r + 1][c] and 1 or 2 end
    end end
    for _ = 1, 4 do local r, c = math.random(N), math.random(N); g[r][c] = sol[r][c] end
    local a, b = E.futCount(N, g, hs, vs, 2), count(N, g, hs, vs, 2)
    check(a == b, "counters agree on an unchecked puzzle")
    if b > 1 then multi = multi + 1 end
end
check(multi > 0, "unchecked random puzzles are often not unique (" .. multi .. "/50)")

-- win check: the answer wins; a swap of two numbers in a row, an empty cell, or a broken sign loses
for N = 4, 6 do
    local sol, g, given, hs, vs = E.futMake(N)
    check(E.futDone(N, sol, hs, vs), N .. "x" .. N .. ": the answer is accepted")
    local t = {}
    for r = 1, N do t[r] = {} for c = 1, N do t[r][c] = sol[r][c] end end
    t[1][1] = 0
    check(not E.futDone(N, t, hs, vs), N .. "x" .. N .. ": an empty cell is rejected")
    t[1][1] = sol[1][1]; t[1][1], t[1][2] = t[1][2], t[1][1]
    check(not E.futDone(N, t, hs, vs), N .. "x" .. N .. ": two numbers swapped in a row is rejected")
    -- a Latin square that breaks a sign: the answer with its rows 1 and 2 swapped, against signs that fit the answer
    t = {}
    for r = 1, N do t[r] = {} for c = 1, N do t[r][c] = sol[r][c] end end
    t[1], t[2] = t[2], t[1]
    local vs2 = {}
    for r = 1, N do vs2[r] = {} end
    vs2[1][1] = sol[1][1] < sol[2][1] and 1 or 2
    local none = {}
    for r = 1, N do none[r] = {} end
    check(E.futDone(N, sol, none, vs2) and not E.futDone(N, t, none, vs2),
        N .. "x" .. N .. ": a valid Latin square against a sign is rejected")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
