-- Bimaru: every generated puzzle has exactly one fleet that fits (counted by an independent solver that
-- places whole ships), and the win check follows the rules. Run: luajit apps/kt_bimaru.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_bimaru.koplugin/app.lua", { "bmFleet", "bmPlace", "bmCount", "bmMake", "bmSolved" })

-- ships longest first, ships of one length in increasing order of their first square; rows and columns
-- never over their count and always with room for what they lack
local function count(N, rc, cc, fleet, hint, limit)
    local order = {}
    for i, l in ipairs(fleet) do order[i] = l end
    table.sort(order, function(a, b) return a > b end)
    local occ, near, rowN, colN, found = {}, {}, {}, {}, 0
    for i = 1, N do rowN[i], colN[i] = 0, 0 end
    for r = 0, N + 1 do occ[r], near[r] = {}, {} for c = 0, N + 1 do near[r][c] = 0 end end
    local function sq(r, c, len, h, k) if h then return r, c + k end return r + k, c end
    local function fits(r, c, len, h)
        for k = 0, len - 1 do
            local rr, c2 = sq(r, c, len, h, k)
            if rr > N or c2 > N or near[rr][c2] > 0 or (hint[rr] and hint[rr][c2] == 2) or rowN[rr] + 1 > rc[rr] or colN[c2] + 1 > cc[c2] then return false end
        end
        if h and rowN[r] + len > rc[r] then return false end
        if not h and colN[c] + len > cc[c] then return false end
        return true
    end
    local function put(r, c, len, h, d)
        for k = 0, len - 1 do
            local rr, c2 = sq(r, c, len, h, k)
            occ[rr][c2] = d > 0 or nil
            rowN[rr] = rowN[rr] + d; colN[c2] = colN[c2] + d
            for dr = -1, 1 do for dc = -1, 1 do near[rr + dr][c2 + dc] = near[rr + dr][c2 + dc] + d end end
        end
    end
    local function room()
        local colFree = {}
        for c = 1, N do colFree[c] = 0 end
        for r = 1, N do
            local free = 0
            for c = 1, N do if near[r][c] == 0 and not (hint[r] and hint[r][c] == 2) then free = free + 1; colFree[c] = colFree[c] + 1 end end
            if rc[r] - rowN[r] > free then return false end
        end
        for c = 1, N do if cc[c] - colN[c] > colFree[c] then return false end end
        return true
    end
    local function rec(i, minStart)
        if found >= limit or not room() then return end
        if i > #order then
            for k = 1, N do if rowN[k] ~= rc[k] or colN[k] ~= cc[k] then return end end
            for r = 1, N do for c = 1, N do if hint[r] and hint[r][c] == 1 and not occ[r][c] then return end end end
            found = found + 1
            return
        end
        local len = order[i]
        local from = (i > 1 and order[i - 1] == len) and minStart or 1
        for start = from, N * N do
            local r, c = math.floor((start - 1) / N) + 1, (start - 1) % N + 1
            for _, h in ipairs(len == 1 and { true } or { true, false }) do
                if fits(r, c, len, h) then put(r, c, len, h, 1); rec(i + 1, start + 1); put(r, c, len, h, -1) end
                if found >= limit then return end
            end
        end
    end
    rec(1, 1)
    return found
end
local function counts(N, ship)
    local rc, cc = {}, {}
    for i = 1, N do rc[i], cc[i] = 0, 0 end
    for r = 1, N do for c = 1, N do if ship[r][c] then rc[r] = rc[r] + 1; cc[c] = cc[c] + 1 end end end
    return rc, cc
end

local t0 = os.clock()
math.randomseed(41)
-- the old way (1 to 4 random hint squares, no check) mostly had several fleets; the counters agree
local multi, agree = 0, 0
for N = 6, 8 do for _ = 1, 30 do
    local fleet = E.bmFleet(N)
    local ship = E.bmPlace(N, fleet)
    local rc, cc = counts(N, ship)
    local hint = {}
    for r = 0, N + 1 do hint[r] = {} end
    for _ = 1, 3 do local r, c = math.random(N), math.random(N); hint[r][c] = ship[r][c] and 1 or 2 end
    local a, b = E.bmCount(N, rc, cc, fleet, hint, 2), count(N, rc, cc, fleet, hint, 2)
    if a == b then agree = agree + 1 end
    if b > 1 then multi = multi + 1 end
end end
check(agree == 90, "app and test counters agree on 90 random fleets (" .. agree .. ")")
check(multi > 45, "unchecked random fleets mostly have several answers (" .. multi .. "/90)")

for level = 1, 5 do
    local N = math.min(10, 5 + level)
    local runs = ({ 200, 200, 150, 40, 20 })[level]
    local good = 0
    for _ = 1, runs do
        local ship, rc, cc, hint, fleet, uniq = E.bmMake(N, level, 4)
        local g = {}
        for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = ship[r][c] and 1 or 2 end end
        local ok = uniq and E.bmSolved(N, g, rc, cc, fleet) and count(N, rc, cc, fleet, hint, 2) == 1
        for r = 1, N do for c = 1, N do if hint[r][c] and hint[r][c] ~= g[r][c] then ok = false end end end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles have exactly one fleet, it agrees with the hints and wins")
end

-- win check: one-square changes lose; a bent ship or a diagonal touch loses even with right counts
do
    local N = 7
    local ship, rc, cc, hint, fleet = E.bmMake(N, 2, 4)
    local g = {}
    for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = ship[r][c] and 1 or 0 end end
    check(E.bmSolved(N, g, rc, cc, fleet), "the answer (empty squares as water) is accepted")
    local rejected = true
    for r = 1, N do for c = 1, N do
        local keep = g[r][c]
        g[r][c] = keep == 1 and 2 or 1
        if E.bmSolved(N, g, rc, cc, fleet) then rejected = false end
        g[r][c] = keep
    end end
    check(rejected, "every one-square change is rejected")
    -- fleet {2,1}: an L of three squares has the right counts for an L but is not a fleet
    local L = { { 1, 1, 0 }, { 1, 0, 0 }, { 0, 0, 0 } }
    check(not E.bmSolved(3, L, { 2, 1, 0 }, { 2, 1, 0 }, { 2, 1 }), "a bent ship is rejected")
    local diag = { { 1, 1, 0 }, { 0, 0, 1 }, { 0, 0, 0 } }
    check(not E.bmSolved(3, diag, { 2, 1, 0 }, { 1, 1, 1 }, { 2, 1 }), "ships touching at a corner are rejected")
    local fine = { { 1, 1, 0 }, { 0, 0, 0 }, { 0, 0, 1 } }
    check(E.bmSolved(3, fine, { 2, 0, 1 }, { 1, 1, 1 }, { 2, 1 }), "a 2 and a 1 apart are accepted")
    local wrongFleet = { { 1, 0, 1 }, { 0, 0, 0 }, { 0, 0, 1 } }
    check(not E.bmSolved(3, wrongFleet, { 2, 0, 1 }, { 1, 0, 2 }, { 2, 1 }), "three 1s for a 2+1 fleet are rejected")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
