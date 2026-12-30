-- Takuzu: every generated puzzle has exactly one answer (counted by an independent row-pattern solver), the
-- answers never repeat a row or a column, and the rule check follows the rules. Run: luajit apps/kt_takuzu.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_takuzu.koplugin/app.lua", { "valid", "solve", "tkDistinct", "tkMake" })

-- every balanced row of length N with no three alike in a row
local function patterns(N)
    local out, cur = {}, {}
    local function rec(i, ones)
        if i > N then if ones == N / 2 then local t = {} for k = 1, N do t[k] = cur[k] end out[#out + 1] = t end return end
        for v = 1, 2 do
            local o = ones + (v == 1 and 1 or 0)
            if o <= N / 2 and (i - 1 - ones) + (v == 2 and 1 or 0) <= N / 2 and not (i >= 3 and cur[i - 1] == v and cur[i - 2] == v) then
                cur[i] = v; rec(i + 1, o)
            end
        end
    end
    rec(1, 0)
    return out
end
local PAT = {}
-- rows one by one from the patterns that fit the givens; columns kept free of three alike and over-full colours
local function count(N, givens, limit)
    PAT[N] = PAT[N] or patterns(N)
    local rows, found = {}, 0
    local function colsOk(r)
        for c = 1, N do
            local k = { 0, 0 }
            for i = 1, r do k[rows[i][c]] = k[rows[i][c]] + 1 end
            if k[1] > N / 2 or k[2] > N / 2 then return false end
            if r >= 3 and rows[r][c] == rows[r - 1][c] and rows[r][c] == rows[r - 2][c] then return false end
        end
        return true
    end
    local function rec(r)
        if found >= limit then return end
        if r > N then found = found + 1 return end
        for _, p in ipairs(PAT[N]) do
            local fits = true
            for c = 1, N do if givens[r][c] > 0 and givens[r][c] ~= p[c] then fits = false break end end
            if fits then rows[r] = p; if colsOk(r) then rec(r + 1) end end
        end
        rows[r] = nil
    end
    rec(1)
    return found
end

local t0 = os.clock()
math.randomseed(61)
for _, N in ipairs({ 6, 8, 10 }) do
    local runs = N == 10 and 40 or 200
    local good, givensN = 0, 0
    for _ = 1, runs do
        local sol, givens = E.tkMake(N)
        local ok = E.tkDistinct(sol, N) and E.valid(sol, N) and count(N, givens, 2) == 1
        for r = 1, N do for c = 1, N do if givens[r][c] > 0 then givensN = givensN + 1; if givens[r][c] ~= sol[r][c] then ok = false end end end end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles have exactly one answer, with no repeated row or column")
    print(string.format("%dx%d: %.1f givens on average", N, N, givensN / runs))
end

-- the rule check: a full grid passes when it has no three alike in a row and equal colours per line
do
    local N = 6
    local sol = E.tkMake(N)
    check(E.valid(sol, N), "the answer passes")
    local rejected = true
    for r = 1, N do for c = 1, N do
        local keep = sol[r][c]
        sol[r][c] = 3 - keep
        if E.valid(sol, N) then rejected = false end
        sol[r][c] = keep
    end end
    check(rejected, "flipping any one square of a full answer is rejected (a row or column gets unbalanced)")
    local three = { { 1, 1, 1, 2, 2, 2 }, { 2, 2, 2, 1, 1, 1 }, { 1, 1, 1, 2, 2, 2 }, { 2, 2, 2, 1, 1, 1 }, { 1, 1, 1, 2, 2, 2 }, { 2, 2, 2, 1, 1, 1 } }
    check(not E.valid(three, N), "three alike in a row is rejected")
    local col = { { 1, 2, 1, 2, 1, 2 }, { 1, 2, 1, 2, 1, 2 }, { 1, 2, 1, 2, 1, 2 }, { 2, 1, 2, 1, 2, 1 }, { 2, 1, 2, 1, 2, 1 }, { 2, 1, 2, 1, 2, 1 } }
    check(not E.valid(col, N), "three alike in a column is rejected")
    local ok = { { 1, 2, 1, 2, 1, 2 }, { 2, 1, 2, 1, 2, 1 }, { 1, 2, 1, 2, 1, 2 }, { 2, 1, 2, 1, 2, 1 }, { 1, 2, 1, 2, 1, 2 }, { 2, 1, 2, 1, 2, 1 } }
    check(E.valid(ok, N) and not E.tkDistinct(ok, N), "a checkerboard passes the app's rules but repeats rows (so answers avoid it)")
    local partial = { { 1, 1, 0, 0, 0, 0 }, {}, {}, {}, {}, {} }
    for r = 2, N do for c = 1, N do partial[r][c] = 0 end end
    check(E.valid(partial, N), "an unfinished grid with no broken rule passes the partial check")
    partial[1][3] = 1
    check(not E.valid(partial, N), "an unfinished grid with three alike is flagged")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
