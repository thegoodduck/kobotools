-- Light Up: every generated puzzle has exactly one answer (counted by an independent solver that picks, row
-- segment by row segment, where each segment's bulb goes), and the win check follows the rules.
-- Run: luajit apps/kt_lightup.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_lightup.koplugin/app.lua", { "luGen", "luCount", "luMake", "luSolved", "luAdj" })

local function count(N, blk, num, limit)
    -- row segments (runs of white squares in a row) in reading order; each holds at most one bulb
    local segs, colSeg, colEnd = {}, {}, {}
    for r = 1, N do
        local c = 1
        while c <= N do
            if blk[r][c] then c = c + 1 else
                local s = { r = r, a = c }
                while c <= N and not blk[r][c] do c = c + 1 end
                s.b = c - 1
                segs[#segs + 1] = s
            end
        end
    end
    -- column segments: id per square, and the last row of each
    local id = 0
    for c = 1, N do
        local r = 1
        while r <= N do
            if blk[r][c] then r = r + 1 else
                id = id + 1
                while r <= N and not blk[r][c] do colSeg[r * 100 + c] = id; r = r + 1 end
                colEnd[id] = r - 1
            end
        end
    end
    local colBulb, bulb, rowLit, found = {}, {}, {}, 0
    local function adj(r, c) local k = 0 for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do if bulb[(r + d[1]) * 100 + c + d[2]] then k = k + 1 end end return k end
    -- numbers above row r are final once row r is done; a number can never go over
    local function wallsOk(rowDone)
        for r = 1, N do for c = 1, N do local k = num[r][c] if k then
            local a = adj(r, c)
            if a > k then return false end
            if r + 1 <= rowDone and a ~= k then return false end
        end end end
        return true
    end
    -- squares whose row segment is decided and whose column segment ended by row rowDone must be lit
    local function litOk(rowDone)
        for r = 1, rowDone do for c = 1, N do
            local cs = colSeg[r * 100 + c]
            if cs and colEnd[cs] <= rowDone and not rowLit[r * 100 + c] and not colBulb[cs] then return false end
        end end
        return true
    end
    local function rec(k)
        if found >= limit then return end
        if k > #segs then
            if wallsOk(N + 1) and litOk(N) then found = found + 1 end
            return
        end
        local s = segs[k]
        local last = (k == #segs) or segs[k + 1].r ~= s.r
        local function after()
            if last and not (wallsOk(s.r) and litOk(s.r)) then return end
            rec(k + 1)
        end
        -- no bulb in this segment
        after()
        for c = s.a, s.b do
            local cs = colSeg[s.r * 100 + c]
            if not colBulb[cs] then
                colBulb[cs] = true; bulb[s.r * 100 + c] = true
                for cc = s.a, s.b do rowLit[s.r * 100 + cc] = true end
                if wallsOk(0) then after() end
                for cc = s.a, s.b do rowLit[s.r * 100 + cc] = nil end
                colBulb[cs] = nil; bulb[s.r * 100 + c] = nil
            end
        end
    end
    rec(1)
    return found
end

local t0 = os.clock()
math.randomseed(31)
-- the old way (random walls, 60% numbered, no check) almost never had one answer; the counters agree
local multi, agree = 0, 0
for N = 5, 7 do for _ = 1, 30 do
    local blk, sol = E.luGen(N)
    local num = {}
    for r = 1, N do num[r] = {} for c = 1, N do if blk[r][c] and math.random() < 0.6 then num[r][c] = E.luAdj(N, sol, r, c) end end end
    local a, b = E.luCount(N, blk, num, 2), count(N, blk, num, 2)
    if a == b then agree = agree + 1 end
    if b > 1 then multi = multi + 1 end
end end
check(agree == 90, "app and test counters agree on 90 random boards (" .. agree .. ")")
check(multi > 45, "unchecked random boards mostly have several answers (" .. multi .. "/90)")

for N = 5, 10 do
    local runs = ({ 200, 200, 150, 100, 40, 20 })[N - 4]
    local good = 0
    for _ = 1, runs do
        local blk, num, sol, uniq = E.luMake(N, 4)
        local ok = uniq and E.luSolved(N, blk, num, sol) and count(N, blk, num, 2) == 1
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles have exactly one answer, and it wins")
end

-- win check: any one-square change to the answer loses
for N = 5, 7 do
    local blk, num, sol = E.luMake(N, 4)
    local rejected = true
    for r = 1, N do for c = 1, N do if not blk[r][c] then
        local keep = sol[r][c]
        if keep then sol[r][c] = nil else sol[r][c] = true end
        if E.luSolved(N, blk, num, sol) then rejected = false end
        sol[r][c] = keep
    end end end
    check(rejected, N .. "x" .. N .. ": adding or removing any one bulb is rejected")
end
do -- rules on a hand-made 3x3 board with a wall in the middle
    local blk = { { false, false, false }, { false, true, false }, { false, false, false } }
    local one, zero = { {}, { [2] = 1 }, {} }, { {}, { [2] = 0 }, {} }
    local corners = { { true }, {}, { [3] = true } }
    check(E.luSolved(3, blk, zero, corners), "opposite corners light everything and fit a 0")
    check(not E.luSolved(3, blk, one, corners), "opposite corners break a 1")
    check(not E.luSolved(3, blk, zero, { { true }, {}, {} }), "a dark square is rejected")
    check(not E.luSolved(3, blk, zero, { { true, nil, true }, {}, { [3] = true } }), "bulbs that see each other are rejected")
    check(E.luSolved(3, blk, one, { { [2] = true }, { true }, { [3] = true } }) == false, "(1,2)+(2,1) see each other? no, but (1,2) and (2,1) both touch the 1")
    check(E.luSolved(3, blk, one, { { [2] = true }, {}, { true, nil, true } }) == false, "(3,1)+(3,3) see each other")
    check(E.luSolved(3, blk, one, { { true }, { [3] = true }, { [2] = true } }) == false, "(2,3)+(3,2) both touch the 1")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
