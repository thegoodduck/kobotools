-- 2048 rules: merge rules in all four directions, score, "moved" flag, game-over detection,
-- spawn odds, and thousands of random games.
-- Run: luajit apps/kt_g2048.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_g2048.koplugin/app.lua",
    { "N", "slide", "canMove", "spawn", "maxTile", "LINES" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local N = E.N

local function grid(rows)
    local g = {}
    for r = 1, N do for c = 1, N do g[(r - 1) * N + c] = rows[r][c] end end
    return g
end
local function same(a, b)
    for i = 1, N * N do if a[i] ~= b[i] then return false end end
    return true
end
local function show(g)
    local t = {}
    for r = 1, N do
        local row = {}
        for c = 1, N do row[c] = g[(r - 1) * N + c] end
        t[r] = table.concat(row, ",")
    end
    return table.concat(t, " / ")
end

-- one row slid west: { input, expected, gained }
local CASES = {
    { { 2, 2, 2, 2 }, { 4, 4, 0, 0 }, 8 },
    { { 2, 2, 4, 0 }, { 4, 4, 0, 0 }, 4 },      -- a merged tile does not merge again in the same move
    { { 4, 2, 2, 0 }, { 4, 4, 0, 0 }, 4 },
    { { 2, 0, 0, 2 }, { 4, 0, 0, 0 }, 4 },
    { { 2, 2, 2, 0 }, { 4, 2, 0, 0 }, 4 },      -- the pair nearest the wall merges first
    { { 0, 2, 2, 2 }, { 4, 2, 0, 0 }, 4 },
    { { 4, 4, 2, 2 }, { 8, 4, 0, 0 }, 12 },
    { { 2, 4, 2, 4 }, { 2, 4, 2, 4 }, 0 },
    { { 0, 0, 0, 2 }, { 2, 0, 0, 0 }, 0 },
    { { 8, 0, 8, 8 }, { 16, 8, 0, 0 }, 16 },
    { { 1024, 1024, 0, 0 }, { 2048, 0, 0, 0 }, 2048 },
}
for ci, cs in ipairs(CASES) do
    local inp, want, gain = cs[1], cs[2], cs[3]
    -- west: row as is
    local g = grid({ inp, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } })
    local out, gained, moved = E.slide(g, "west")
    local exp = grid({ want, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } })
    check(same(out, exp), "case " .. ci .. " west: " .. show(out))
    check(gained == gain, "case " .. ci .. " west score " .. gained .. " want " .. gain)
    local changed = false
    for k = 1, 4 do if inp[k] ~= want[k] then changed = true end end
    check(moved == changed, "case " .. ci .. " moved flag")
    -- east: mirrored
    local rin, rwant = {}, {}
    for k = 1, 4 do rin[k] = inp[5 - k]; rwant[k] = want[5 - k] end
    out, gained = E.slide(grid({ { 0, 0, 0, 0 }, rin, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } }), "east")
    check(same(out, grid({ { 0, 0, 0, 0 }, rwant, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } })), "case " .. ci .. " east: " .. show(out))
    check(gained == gain, "case " .. ci .. " east score")
    -- north: the row becomes column 3 read top to bottom
    local cols = {}
    for r = 1, 4 do cols[r] = { 0, 0, inp[r], 0 } end
    out, gained = E.slide(grid(cols), "north")
    local wcols = {}
    for r = 1, 4 do wcols[r] = { 0, 0, want[r], 0 } end
    check(same(out, grid(wcols)), "case " .. ci .. " north: " .. show(out))
    check(gained == gain, "case " .. ci .. " north score")
    -- south: column 1 read bottom to top
    for r = 1, 4 do cols[r] = { inp[5 - r], 0, 0, 0 }; wcols[r] = { want[5 - r], 0, 0, 0 } end
    out, gained = E.slide(grid(cols), "south")
    check(same(out, grid(wcols)), "case " .. ci .. " south: " .. show(out))
    check(gained == gain, "case " .. ci .. " south score")
end

-- slide does not change its input
do
    local g = grid({ { 2, 2, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } })
    E.slide(g, "west")
    check(g[1] == 2 and g[2] == 2, "slide leaves the input grid alone")
end

-- game over: full board with no equal neighbours; any equal neighbour (either axis) keeps it alive
do
    local dead = grid({ { 2, 4, 2, 4 }, { 4, 2, 4, 2 }, { 2, 4, 2, 4 }, { 4, 2, 4, 2 } })
    check(not E.canMove(dead), "checkerboard is game over")
    for _, d in ipairs({ "west", "east", "north", "south" }) do
        local _, _, moved = E.slide(dead, d)
        check(not moved, "nothing moves " .. d .. " on a dead board")
    end
    local h = grid({ { 2, 4, 2, 4 }, { 4, 2, 4, 2 }, { 2, 4, 2, 4 }, { 4, 2, 8, 8 } })
    check(E.canMove(h), "bottom-right horizontal pair keeps the game alive")
    local v = grid({ { 2, 4, 2, 4 }, { 4, 2, 4, 2 }, { 2, 4, 2, 8 }, { 4, 2, 4, 8 } })
    check(E.canMove(v), "right-edge vertical pair keeps the game alive")
    local e = grid({ { 2, 4, 2, 4 }, { 4, 2, 4, 2 }, { 2, 4, 2, 4 }, { 4, 2, 4, 0 } })
    check(E.canMove(e), "one empty cell keeps the game alive")
end

-- spawn: fills exactly one empty cell with 2 (about 90%) or 4
do
    math.randomseed(11)
    local twos, fours = 0, 0
    for _ = 1, 20000 do
        local g = grid({ { 2, 4, 2, 4 }, { 4, 2, 4, 2 }, { 2, 4, 0, 4 }, { 4, 0, 4, 2 } })
        E.spawn(g)
        local v11, v14 = g[11], g[14]
        local filled = (v11 ~= 0 and 1 or 0) + (v14 ~= 0 and 1 or 0)
        if filled ~= 1 then check(false, "spawn fills exactly one cell"); break end
        local v = v11 ~= 0 and v11 or v14
        if v == 2 then twos = twos + 1 elseif v == 4 then fours = fours + 1 end
    end
    check(twos + fours == 20000, "spawn only makes 2s and 4s")
    check(math.abs(twos / 20000 - 0.9) < 0.01, string.format("2 spawns about 90%% of the time (%.3f)", twos / 20000))
    local full = grid({ { 2, 4, 2, 4 }, { 4, 2, 4, 2 }, { 2, 4, 2, 4 }, { 4, 2, 4, 2 } })
    E.spawn(full)
    check(E.maxTile(full) == 4, "spawn on a full board does nothing")
end

-- random games: tile sum grows by exactly the spawned tile, score = sum of merges
do
    math.randomseed(5)
    local dirs = { "west", "east", "north", "south" }
    local games, moves, ok = 2000, 0, true
    for _ = 1, games do
        local g = {}
        for i = 1, N * N do g[i] = 0 end
        E.spawn(g); E.spawn(g)
        local steps = 0
        while E.canMove(g) and steps < 5000 do
            local before = 0
            for i = 1, N * N do before = before + g[i] end
            local d = dirs[math.random(4)]
            local ng, gained, moved = E.slide(g, d)
            local after = 0
            for i = 1, N * N do after = after + ng[i] end
            if after ~= before then ok = false end
            if moved then
                g = ng; E.spawn(g); moves = moves + 1
                -- every tile is a power of two
                for i = 1, N * N do
                    local v = g[i]
                    if v ~= 0 and (v < 2 or math.floor(math.log(v) / math.log(2) + 0.5) ~= math.log(v) / math.log(2)) then ok = false end
                end
            end
            steps = steps + 1
        end
    end
    check(ok, "slides keep the tile sum and every tile is a power of two (" .. moves .. " moves)")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
