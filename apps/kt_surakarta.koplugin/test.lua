-- Surakarta rules: the start (16 opening steps), steps never capture, captures only along a circuit
-- after at least one corner loop (small and big loops, either way round), blocked paths, the moving
-- piece's own point counting as empty, the 60-move rule, and random and computer games.
-- Run: luajit apps/kt_surakarta.koplugin/test.lua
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
local g, D, opt = duel("surakarta")
local N = 6
local function pos(pieces, turn)
    local b, cnt = {}, { 0, 0 }
    for r = 1, N do b[r] = {} end
    for _, p in ipairs(pieces) do b[p[1]][p[2]] = p[3]; cnt[p[3]] = cnt[p[3]] + 1 end
    return { b = b, turn = turn or 1, quiet = 0, n = cnt }
end
local function caps(s)
    local t = {}
    for _, m in ipairs(g.moves(s)) do if m.cap then t[#t + 1] = m end end
    return t
end
local function capTo(s, r1, c1, r2, c2)
    for _, m in ipairs(caps(s)) do if m[1] == r1 and m[2] == c1 and m[3] == r2 and m[4] == c2 then return m end end
end

local s0 = g.new(opt, {})
check(s0.n[1] == 12 and s0.n[2] == 12 and s0.b[6][1] == 1 and s0.b[1][6] == 2 and not s0.b[3][3], "start: two full rows each")
check(#g.moves(s0) == 16 and #caps(s0) == 0, "16 opening steps, no capture")
-- steps: 8 directions, never onto a piece
do
    local s = pos({ { 3, 3, 1 }, { 3, 4, 2 } })
    local steps = 0
    for _, m in ipairs(g.moves(s)) do if not m.cap then steps = steps + 1 end end
    check(steps == 7, "a lone piece steps in 7 directions when one neighbour is taken")
end
-- small loop: (2,3) runs west along row 2, round the top-left loop, onto (1,2)
do
    local s = pos({ { 2, 3, 1 }, { 1, 2, 2 } })
    check(capTo(s, 2, 3, 1, 2), "capture round the small top-left loop")
    local t = pos({ { 2, 3, 1 }, { 1, 2, 2 }, { 2, 2, 1 } })
    check(not capTo(t, 2, 3, 1, 2), "an own piece on the way blocks it")
    local u = pos({ { 2, 3, 1 }, { 1, 2, 2 }, { 2, 1, 2 }, { 2, 4, 1 } })
    check(not capTo(u, 2, 3, 1, 2) and not capTo(u, 2, 3, 2, 1), "an enemy piece before the loop blocks it and can't be taken without a loop")
    local v = pos({ { 2, 3, 1 }, { 1, 2, 2 }, { 2, 1, 2 } })
    check(capTo(v, 2, 3, 1, 2), "the long way round the other three loops still reaches (1,2)")
end
-- big loop: (3,1) round the top-left big loop onto column 3
do
    local s = pos({ { 3, 1, 1 }, { 4, 3, 2 } })
    check(capTo(s, 3, 1, 4, 3), "capture round the big top-left loop down column 3")
    local t = pos({ { 3, 1, 1 }, { 3, 5, 2 }, { 1, 3, 1 } })
    check(not capTo(t, 3, 1, 3, 5), "straight along a line without a loop is no capture")
    t.b[1][3] = nil
    check(capTo(t, 3, 1, 3, 5), "but the long way round all four big loops is")
end
-- the moving piece's own point counts as empty: from (2,2) west, round the loop, back down column 2
do
    local s = pos({ { 2, 2, 1 }, { 4, 2, 2 } })
    check(capTo(s, 2, 2, 4, 2), "a piece may pass its own starting point on the way round")
end
-- two loops in a row, and the other direction
do
    local s = pos({ { 2, 6, 1 }, { 5, 6, 2 } })
    -- from (2,6) east: loop to (1,5), down column 5 to (6,5), loop to (5,6)
    check(capTo(s, 2, 6, 5, 6), "two loops on the way still count")
    local t = pos({ { 5, 1, 2 }, { 6, 2, 1 } }, 2)
    check(capTo(t, 5, 1, 6, 2), "Red captures round the small bottom-left loop")
end
-- corners are on no circuit: a piece there can only step
do
    local s = pos({ { 1, 1, 1 }, { 6, 6, 2 }, { 2, 5, 2 } })
    check(#caps(s) == 0, "a corner piece can't capture")
end
-- play and the end
do
    local s = pos({ { 2, 3, 1 }, { 1, 2, 2 } })
    local nx = g.play(s, capTo(s, 2, 3, 1, 2))
    check(nx.b[1][2] == 1 and not nx.b[2][3] and nx.n[2] == 0 and nx.quiet == 0 and g.over(nx) == 1, "the capture takes the piece; no Red pieces left: Blue wins")
    local q = pos({ { 1, 1, 1 }, { 1, 3, 1 }, { 6, 6, 2 } })
    q.quiet = 60
    check(g.over(q) == 1, "60 moves without a capture: more pieces wins")
end
-- random games: counts match the board; the computer moves legally
do
    math.randomseed(17)
    local okc, ended, aiOK = true, 0, true
    for gi = 1, 80 do
        local s = g.new(opt, {})
        for ply = 1, 2000 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 10 == 0 and ply % 5 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 2 })
                local found = false
                for _, x in ipairs(ms) do if x[1] == m[1] and x[2] == m[2] and x[3] == m[3] and x[4] == m[4] then found = true end end
                if not found then aiOK = false end
            else m = ms[math.random(#ms)] end
            if m.cap and s.b[m[3]][m[4]] ~= 3 - s.turn then okc = false end
            s = g.play(s, m)
            local c = { 0, 0 }
            for r2 = 1, N do for c2 = 1, N do local v = s.b[r2][c2] if v then c[v] = c[v] + 1 end end end
            if c[1] ~= s.n[1] or c[2] ~= s.n[2] then okc = false end
        end
    end
    check(okc, "captures only take enemy pieces and counts match the board")
    check(ended == 80, "all 80 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
