-- Star Battle: every generated puzzle has exactly one answer (counted by an independent region-by-region
-- solver), regions are whole, and the win check follows the rules. Run: luajit apps/kt_starbattle.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_starbattle.koplugin/app.lua", { "sbCount", "sbRegions", "sbMake", "sbSolved" })

-- independent count: place one star per region, smallest region first; rows, columns and touching checked
local function count(N, reg, limit)
    local cells = {}
    for r = 1, N do for c = 1, N do local k = reg[r][c]; cells[k] = cells[k] or {}; table.insert(cells[k], { r, c }) end end
    local order = {}
    for k = 1, N do if not cells[k] then return 0 end order[k] = k end
    table.sort(order, function(a, b) return #cells[a] < #cells[b] end)
    local rowU, colU, stars, found, sol = {}, {}, {}, 0, nil
    local function touches(r, c)
        for _, s in ipairs(stars) do if math.abs(s[1] - r) <= 1 and math.abs(s[2] - c) <= 1 then return true end end
        return false
    end
    local function rec(i)
        if found >= limit then return end
        if i > N then
            found = found + 1
            sol = {}
            for _, s in ipairs(stars) do sol[s[1]] = s[2] end
            return
        end
        for _, p in ipairs(cells[order[i]]) do
            local r, c = p[1], p[2]
            if not rowU[r] and not colU[c] and not touches(r, c) then
                rowU[r], colU[c] = true, true
                stars[#stars + 1] = p
                rec(i + 1)
                stars[#stars] = nil
                rowU[r], colU[c] = nil, nil
            end
        end
    end
    rec(1)
    return found, sol
end
local function connected(N, reg, k)
    local start, total = nil, 0
    for r = 1, N do for c = 1, N do if reg[r][c] == k then total = total + 1; start = start or { r, c } end end end
    if not start then return false end
    local seen, stack, m = { [start[1] * 100 + start[2]] = true }, { start }, 0
    while #stack > 0 do
        local p = table.remove(stack); m = m + 1
        for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
            local rr, cc = p[1] + d[1], p[2] + d[2]
            if reg[rr] and reg[rr][cc] == k and not seen[rr * 100 + cc] then seen[rr * 100 + cc] = true; stack[#stack + 1] = { rr, cc } end
        end
    end
    return m == total
end

local t0 = os.clock()
math.randomseed(21)
-- the old way (regions grown at random, no check) almost never had one answer; the counters agree
local multi, agree = 0, 0
for N = 5, 8 do for _ = 1, 25 do
    local reg = E.sbRegions(N)
    local a, b = E.sbCount(N, reg, 2), count(N, reg, 2)
    if a == b then agree = agree + 1 end
    if b > 1 then multi = multi + 1 end
end end
check(agree == 100, "app and test counters agree on 100 random region maps (" .. agree .. ")")
check(multi > 50, "unchecked random regions mostly have several answers (" .. multi .. "/100)")

-- generated puzzles, sizes 5..10 as levels 1..6+ use them
for N = 5, 10 do
    local runs = N <= 8 and 200 or (N == 9 and 60 or 25)
    local good = 0
    for _ = 1, runs do
        local reg, pos, uniq = E.sbMake(N, 4)
        local ok = uniq
        for k = 1, N do if not connected(N, reg, k) then ok = false end end
        local m, sol = count(N, reg, 2)
        if m ~= 1 then ok = false end
        for r = 1, N do if not sol or sol[r] ~= pos[r] then ok = false end end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles have whole regions and exactly one answer, the intended one")
end

-- win check
for N = 5, 7 do
    local reg, pos = E.sbMake(N, 4)
    local star = {}
    for r = 1, N do star[r] = {} star[r][pos[r]] = 1 end
    check(E.sbSolved(N, reg, star), N .. "x" .. N .. ": the answer is accepted")
    star[1][(pos[1] % N) + 1] = 2 -- a dot does not count as a star
    check(E.sbSolved(N, reg, star), N .. "x" .. N .. ": dots are ignored")
    local rejected = true
    for r = 1, N do for c = 1, N do
        local keep = star[r][c]
        if keep == 1 then star[r][c] = nil else star[r][c] = 1 end
        if E.sbSolved(N, reg, star) then rejected = false end
        star[r][c] = keep
    end end
    check(rejected, N .. "x" .. N .. ": adding or removing any one star is rejected")
end
-- touching diagonally is rejected even when rows, columns and regions are fine
do
    local N = 4
    local reg = { { 1, 1, 1, 1 }, { 2, 2, 2, 1 }, { 3, 3, 4, 4 }, { 3, 3, 4, 4 } }
    local star = { { [2] = 1 }, { [4] = 1 }, { [1] = 1 }, { [3] = 1 } } -- 2,4,1,3: no touching
    check(not E.sbSolved(N, reg, star), "4x4: two stars in one region (none in another) rejected")
    reg = { { 1, 1, 1, 1 }, { 2, 2, 2, 2 }, { 3, 3, 3, 3 }, { 4, 4, 4, 4 } }
    check(E.sbSolved(N, reg, star), "4x4 rows as regions: 2,4,1,3 accepted")
    star = { { [1] = 1 }, { [2] = 1 }, { [3] = 1 }, { [4] = 1 } }
    check(not E.sbSolved(N, reg, star), "4x4: diagonal neighbours rejected")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
