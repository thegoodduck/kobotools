-- Slitherlink: every generated puzzle has exactly one loop (counted by an independent solver that colours
-- squares inside/outside instead of drawing edges), and the win check follows the rules.
-- Run: luajit apps/kt_slitherlink.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_slitherlink.koplugin/app.lua", { "slCount", "slRegion", "slOutline", "slMake", "slCheck" })

-- A single loop is the border of a set of squares that is one piece, whose outside is one piece too (no holes),
-- with no two squares meeting only at a corner. A clue counts the neighbours (outside the grid: out) of the
-- other colour. Squares are coloured in reading order; clues and corners are checked as soon as they are known.
local function count(R, C, clue, limit)
    local x = {} -- 1 inside, 0 outside, nil unknown; out of the grid: 0
    for r = 0, R + 1 do x[r] = {} end
    local function at(r, c) if r < 1 or r > R or c < 1 or c > C then return 0 end return x[r][c] end
    local found = 0
    local function clueOk(r, c)
        if r < 1 or r > R or c < 1 or c > C or clue[r][c] < 0 or x[r][c] == nil then return true end
        local diff, open = 0, 0
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local v = at(r + d[1], c + d[2])
            if v == nil then open = open + 1 elseif v ~= x[r][c] then diff = diff + 1 end
        end
        return diff <= clue[r][c] and diff + open >= clue[r][c]
    end
    local function blockOk(r, c) -- 2x2 with top-left (r,c): not a lone diagonal pair
        local a, b, cc, d = at(r, c), at(r, c + 1), at(r + 1, c), at(r + 1, c + 1)
        if a == nil or b == nil or cc == nil or d == nil then return true end
        return not (a == d and b == cc and a ~= b)
    end
    local function connected(v, withBorder)
        local seen, stack, total = {}, {}, 0
        for r = 0, R + 1 do for c = 0, C + 1 do
            local inGrid = r >= 1 and r <= R and c >= 1 and c <= C
            if (inGrid and x[r][c] == v) or (withBorder and not inGrid) then
                total = total + 1
                if #stack == 0 and not seen[r * 100 + c] then seen[r * 100 + c] = true; stack[1] = { r, c } end
            end
        end end
        if total == 0 then return false end
        local m = 0
        while #stack > 0 do
            local p = table.remove(stack); m = m + 1
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local r, c = p[1] + d[1], p[2] + d[2]
                if r >= 0 and r <= R + 1 and c >= 0 and c <= C + 1 and not seen[r * 100 + c] then
                    local inGrid = r >= 1 and r <= R and c >= 1 and c <= C
                    if (inGrid and x[r][c] == v) or (withBorder and not inGrid) then seen[r * 100 + c] = true; stack[#stack + 1] = { r, c } end
                end
            end
        end
        return m == total
    end
    local function rec(k)
        if found >= limit then return end
        if k > R * C then
            if connected(1, false) and connected(0, true) then found = found + 1 end
            return
        end
        local r, c = math.floor((k - 1) / C) + 1, (k - 1) % C + 1
        for v = 0, 1 do
            x[r][c] = v
            local ok = clueOk(r, c) and clueOk(r - 1, c) and clueOk(r, c - 1) and blockOk(r - 1, c - 1)
                and (c < C or blockOk(r - 1, c)) and (r < R or blockOk(r, c - 1)) and (r < R or c < C or blockOk(r, c))
            if ok then rec(k + 1) end
            x[r][c] = nil
        end
    end
    rec(1)
    return found
end

local t0 = os.clock()
math.randomseed(51)
local function rawPuzzle(level)
    local R = level <= 2 and 5 or (level <= 4 and 6 or (level <= 7 and 7 or 8))
    local keep = math.max(0.55, 0.92 - level * 0.04)
    local region = E.slRegion(R, R)
    local H, V, full = E.slOutline(R, R, region)
    local clue = {}
    for r = 1, R do clue[r] = {} for c = 1, R do clue[r][c] = math.random() < keep and full[r][c] or -1 end end
    return R, clue, H, V
end
-- the old way (clues hidden at random, no check) often had several loops at higher levels; the counters agree
local multi, agree = 0, 0
for i = 1, 60 do
    local R, clue = rawPuzzle(3 + i % 10)
    local a, b = E.slCount(R, R, clue, 2), count(R, R, clue, 2)
    if a == b then agree = agree + 1 end
    if b > 1 then multi = multi + 1 end
end
check(agree == 60, "app and test counters agree on 60 unchecked puzzles (" .. agree .. ")")
check(multi > 10, "unchecked puzzles at levels 3-12 often have several loops (" .. multi .. "/60)")

for _, level in ipairs({ 1, 3, 5, 8, 12 }) do
    local runs = 200
    local good, R = 0, nil
    for _ = 1, runs do
        local RR, C, region, clue, uniq = E.slMake(level, 4)
        R = RR
        local H, V = E.slOutline(R, C, region)
        if uniq and E.slCheck(R, C, clue, H, V) and count(R, C, clue, 2) == 1 then good = good + 1 end
    end
    check(good == runs, "level " .. level .. " (" .. R .. "x" .. R .. "): " .. good .. "/" .. runs .. " puzzles have exactly one loop, and it wins")
end

-- win check
do
    local R, C, region, clue = E.slMake(6, 4)
    local H, V = E.slOutline(R, C, region)
    check(E.slCheck(R, C, clue, H, V), "the answer wins")
    local rejected = true
    for j = 0, R do for i = 0, C - 1 do local k = H[j][i]; H[j][i] = 1 - k; if E.slCheck(R, C, clue, H, V) then rejected = false end H[j][i] = k end end
    for j = 0, R - 1 do for i = 0, C do local k = V[j][i]; V[j][i] = 1 - k; if E.slCheck(R, C, clue, H, V) then rejected = false end V[j][i] = k end end
    check(rejected, "adding or removing any one line is rejected")
    -- two separate loops that satisfy every clue still lose: a 3x3 board, no clues, two 1x1 squares far apart
    local none = { { -1, -1, -1 }, { -1, -1, -1 }, { -1, -1, -1 } }
    local reg2 = { { true, false, false }, { false, false, false }, { false, false, true } }
    local H2, V2 = E.slOutline(3, 3, reg2)
    check(not E.slCheck(3, 3, none, H2, V2), "two loops are rejected")
    local reg1 = { { true, true, false }, { false, true, false }, { false, false, false } }
    local H1, V1 = E.slOutline(3, 3, reg1)
    check(E.slCheck(3, 3, none, H1, V1), "one loop with no clues wins")
    local marked = { [0] = {}, {}, {}, {} } -- an x mark (2) is not a line
    for j = 0, 3 do marked[j] = {} for i = 0, 2 do marked[j][i] = H1[j][i] == 1 and 1 or 2 end end
    check(E.slCheck(3, 3, none, marked, V1), "x marks are not lines")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
