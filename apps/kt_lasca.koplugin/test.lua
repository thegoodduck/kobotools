-- Lasca rules: the start (11 men each, 6 opening moves), men forward only and officers both ways,
-- compulsory taking of only the top man, columns that change hands, chains of takes (not over the same
-- column twice), promotion ending the move, losing when stuck, and random and computer games.
-- Run: luajit apps/kt_lasca.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
-- open the app with stand-ins for ktkit and the duel engine's screen, and keep the game table it hands to D.run
local function duel(app, optOver)
    local D = dofile("apps/kt_kit.koplugin/ktduel.lua")
    local g
    local any
    any = setmetatable({}, { __index = function() return any end, __call = function() return any end })
    local function settings()
        return { readSetting = function(_, _, d) return d end, saveSetting = function() end, delSetting = function() end, flush = function() end }
    end
    local K = setmetatable({ settings = settings, seed = function() end }, { __index = function() return any end })
    local oldK, oldD = package.loaded.ktkit, package.loaded.ktduel
    package.loaded.ktkit = K
    package.loaded.ktduel = setmetatable({ run = function(t) g = t end }, { __index = D })
    assert(loadfile("apps/kt_" .. app .. ".koplugin/app.lua"))()(function() end)
    package.loaded.ktkit, package.loaded.ktduel = oldK, oldD
    local opt = {}
    for _, o in ipairs(g.options or {}) do opt[o.key] = o.values[o.default or 1] end
    for k, v in pairs(optOver or {}) do opt[k] = v end
    return g, D, opt
end
local R = dofile("apps/kt_lasca.koplugin/rules.lua")
local g, D, opt = duel("lasca")
local N = 7
-- columns at squares; everything else empty
local function pos(list, turn)
    local b = {}
    for r = 1, N do b[r] = {} for c = 1, N do b[r][c] = "" end end
    for _, p in ipairs(list) do b[p[1]][p[2]] = p[3] end
    return { b = b, turn = turn or 1, ply = 0 }
end
local function ends(ms)
    local t = {}
    for _, m in ipairs(ms) do local a, z = m.path[1], m.path[#m.path] t[#t + 1] = a[1] .. a[2] .. ">" .. z[1] .. z[2] .. "/" .. m.n end
    table.sort(t)
    return table.concat(t, " ")
end
local function men(s) local k = 0 for r = 1, N do for c = 1, N do k = k + #s.b[r][c] end end return k end

local s0 = R.new()
do
    local c = R.count(s0)
    check(c[1] == 11 and c[2] == 11 and men(s0) == 22, "start: 11 men each")
    check(s0.b[7][1] == "w" and s0.b[1][1] == "r" and s0.b[4][4] == "" and s0.turn == 1, "White below, Red above, the middle row empty, White first")
    check(#R.moves(s0) == 6, "6 opening moves")
end
-- men step diagonally forward only; officers both ways
do
    check(ends(R.moves(pos({ { 4, 4, "w" }, { 1, 1, "r" } }))) == "44>33/0 44>35/0", "a White man steps up-left or up-right")
    check(ends(R.moves(pos({ { 4, 4, "r" }, { 7, 7, "w" } }, 2))) == "44>53/0 44>55/0", "a Red man steps down")
    check(#R.moves(pos({ { 4, 4, "W" }, { 1, 1, "r" } })) == 4, "an officer steps in all four diagonal directions")
end
-- taking: compulsory, top man only, the column changes hands
do
    local s = pos({ { 5, 3, "w" }, { 4, 4, "rw" }, { 1, 7, "r" } })
    local ms = R.moves(s)
    check(#ms == 1 and ms[1].n == 1, "the take is compulsory: it is the only move")
    local nx = R.play(s, ms[1])
    check(nx.b[3][5] == "wr" and nx.b[4][4] == "w" and nx.b[5][3] == "", "only the top man is taken, under the jumping man; the White man left behind is free again")
    check(R.count(nx)[1] == 2 and R.count(nx)[2] == 1 and men(nx) == men(s), "the freed column now belongs to White; no man disappears")
    local back = pos({ { 4, 4, "w" }, { 5, 5, "r" }, { 1, 1, "r" } })
    check(#R.moves(back) == 2 and R.moves(back)[1].n == 0, "a man can't take backwards")
    local off = pos({ { 4, 4, "W" }, { 5, 5, "r" }, { 1, 1, "r" } })
    check(ends(R.moves(off)) == "44>66/1", "an officer takes backwards")
end
-- chains: keep jumping; choose between routes; never the same column twice
do
    local s = pos({ { 7, 1, "w" }, { 6, 2, "r" }, { 4, 2, "r" }, { 4, 4, "r" }, { 1, 7, "r" } })
    check(ends(R.moves(s)) == "71>31/2 71>35/2", "a double take, with two routes to choose from")
    local loop = pos({ { 5, 3, "W" }, { 4, 2, "r" }, { 2, 2, "r" }, { 2, 4, "r" }, { 4, 4, "r" } })
    -- the officer can go round the four columns and back to its own square
    local okLoop = false
    for _, m in ipairs(R.moves(loop)) do if m.n == 4 then okLoop = true end end
    check(okLoop, "an officer can take four columns in a ring, ending where it started")
    local twice = pos({ { 5, 3, "W" }, { 4, 4, "rrr" }, { 1, 1, "r" } })
    local mx = 0
    for _, m in ipairs(R.moves(twice)) do if m.n > mx then mx = m.n end end
    check(mx == 1, "a column (even a tall one) is jumped only once in a turn")
end
-- promotion: on the far row; it ends the move
do
    local s = pos({ { 2, 2, "w" }, { 7, 7, "r" } })
    local nx = R.play(s, R.moves(s)[1])
    check(nx.b[1][1] == "W" or nx.b[1][3] == "W", "a White man reaching row 1 becomes an officer")
    local t = pos({ { 3, 3, "w" }, { 2, 2, "r" }, { 2, 4, "r" }, { 7, 7, "r" } })
    -- 3,3 takes 2,2 onto 1,1 and is promoted there; it may not go on to take more
    local ms = R.moves(t)
    local okP = #ms == 2
    for _, m in ipairs(ms) do if m.n ~= 1 then okP = false end end
    check(okP, "becoming an officer ends the move")
    local u = pos({ { 3, 3, "w" }, { 2, 2, "r" }, { 7, 7, "r" } })
    local ux = R.play(u, R.moves(u)[1])
    check(ux.b[1][1] == "Wr", "the new officer keeps its prisoner underneath")
end
-- the end: no columns or no moves
do
    local s = pos({ { 1, 1, "r" }, { 2, 2, "w" }, { 3, 3, "w" } }, 2)
    check(#R.moves(s) == 0, "a Red man blocked in the corner has no move (Red loses)")
    local gone = pos({ { 4, 4, "w" } }, 2)
    check(#R.moves(gone) == 0, "no Red column at all: no move")
end
-- the app plays these rules: random and computer games keep 22 men, every game ends
do
    math.randomseed(31)
    local ended, okc, aiOK = 0, true, true
    for gi = 1, 100 do
        local s = g.new(opt, {})
        for ply = 1, 400 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 10 == 0 and ply % 4 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 2 })
                local found = false
                for _, x in ipairs(ms) do
                    if #x.path == #m.path then
                        local same = true
                        for i = 1, #x.path do if x.path[i][1] ~= m.path[i][1] or x.path[i][2] ~= m.path[i][2] then same = false end end
                        if same then found = true end
                    end
                end
                if not found then aiOK = false end
            else m = ms[math.random(#ms)] end
            s = g.play(s, m)
            if men(s) ~= 22 then okc = false end
            for r2 = 1, N do for c2 = 1, N do if s.b[r2][c2] ~= "" and (r2 + c2) % 2 == 1 then okc = false end end end
        end
    end
    check(okc, "always 22 men, always on the playing squares")
    check(ended == 100, "all 100 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
