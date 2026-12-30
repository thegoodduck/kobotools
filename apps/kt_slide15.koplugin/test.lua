-- Slide puzzle rules: every shuffle is solvable (permutation parity + blank row, the classic
-- 15-puzzle test) and never already solved, for 3x3, 4x4 and 5x5; taps slide whole rows/columns.
-- Run: luajit apps/kt_slide15.koplugin/test.lua
SZ = {}
dofile("tools/lib/engine.lua")("apps/kt_slide15.koplugin/app.lua", {})
local M = SZ
SZ = nil
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function obj(size)
    local o = setmetatable({ n = size, best = {} }, { __index = M })
    o.save = function() end
    o.refresh = function() end
    return o
end
-- the classic test: odd width -> even inversions; even width -> inversions + blank's row counted
-- from the bottom (1 = bottom) is odd. Checked on the solved board and a one-swap board below.
local function solvable(t, size)
    local inv, flat = 0, {}
    for i = 1, size * size do if t[i] ~= 0 then flat[#flat + 1] = t[i] end end
    for i = 1, #flat do for j = i + 1, #flat do if flat[i] > flat[j] then inv = inv + 1 end end end
    if size % 2 == 1 then return inv % 2 == 0 end
    local blank
    for i = 1, size * size do if t[i] == 0 then blank = i end end
    local rowFromBottom = size - math.floor((blank - 1) / size) -- 1 = bottom row
    return (inv + rowFromBottom) % 2 == 1
end
-- the solved board itself must pass the test (sanity of the formula)
for size = 3, 5 do
    local t = {}
    for i = 1, size * size - 1 do t[i] = i end
    t[size * size] = 0
    check(solvable(t, size), size .. "x" .. size .. " solved board passes the parity test")
    local u = {}
    for i = 1, #t do u[i] = t[i] end
    u[1], u[2] = u[2], u[1]
    check(not solvable(u, size), size .. "x" .. size .. " with two tiles swapped fails the parity test")
end
math.randomseed(4)
for size = 3, 5 do
    local okAll, okPerm = true, true
    for _ = 1, 300 do
        local o = obj(size)
        o:shuffle()
        if not solvable(o.t, size) or o:solved() then okAll = false end
        local seen = {}
        for i = 1, size * size do seen[o.t[i]] = true end
        for v = 0, size * size - 1 do if not seen[v] then okPerm = false end end
    end
    check(okAll, size .. "x" .. size .. ": 300 shuffles all solvable and none solved")
    check(okPerm, size .. "x" .. size .. ": shuffles hold every tile once")
end
-- taps: a tap in the blank's row or column slides the tiles between; other taps do nothing
do
    local o = obj(4)
    o.t = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0, 13, 14, 15 } -- blank bottom-left
    o.moves = 0
    o:tapCell(1, 1) -- not in line with the blank (0,3)
    check(o.moves == 0, "a tap off the blank's row and column does nothing")
    o:tapCell(0, 0) -- top of the blank's column: 1 5 9 slide down
    check(o.t[1] == 0 and o.t[5] == 1 and o.t[9] == 5 and o.t[13] == 9 and o.moves == 1, "tapping up the column slides three tiles down in one move")
    o:tapCell(0, 3) -- back up
    check(table.concat(o.t, ",") == "1,2,3,4,5,6,7,8,9,10,11,12,0,13,14,15", "tapping the far end slides them back")
    o:tapCell(3, 3) -- 13 14 15 slide left: solved
    check(o:solved() and o.moves == 3, "sliding the bottom row solves it")
    o:tapCell(2, 3)
    check(o.moves == 3, "a solved board takes no more taps")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
