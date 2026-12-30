-- Neutron rules: the start (Blue first moves a piece only: 13 slides), slides always go as far as they
-- can, the neutron then a piece each turn, the neutron home wins (also for the other side), a trapped
-- neutron loses, and random and computer games.
-- Run: luajit apps/kt_neutron.koplugin/test.lua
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
local g, D, opt = duel("neutron")
local N = 5
-- rows of "." "B" (Blue, home row 5) "R" (Red, home row 1) "N" (the neutron)
local function pos(rows, turn)
    local b = {}
    for r = 1, N do
        b[r] = {}
        for c = 1, N do
            local ch = rows[r]:sub(c, c)
            b[r][c] = ch == "B" and 1 or (ch == "R" and 2 or (ch == "N" and 3 or nil))
        end
    end
    return { b = b, turn = turn or 1, ply = 5 }
end
local function count(ms, f) local k = 0 for _, m in ipairs(ms) do if f(m) then k = k + 1 end end return k end

local s0 = g.new(opt, {})
check(s0.b[3][3] == 3 and s0.b[5][1] == 1 and s0.b[1][5] == 2 and s0.first, "start: neutron in the middle, Blue on row 5, Red on row 1")
local ms0 = g.moves(s0)
check(#ms0 == 13 and count(ms0, function(m) return m.n ~= nil end) == 0, "Blue's first turn: 13 piece slides, no neutron move")
do
    local s1 = g.play(s0, ms0[1])
    check(not s1.first and s1.turn == 2, "after that it is Red, and the neutron comes first")
    local ms = g.moves(s1)
    check(#ms > 0 and count(ms, function(m) return m.n == nil end) == 0, "every Red move starts with the neutron")
end
-- slides go as far as they can
do
    local s = pos({ "RRRRR", ".....", "..N..", ".....", "B...B" }, 1)
    s.first = true
    local ends = {}
    for _, m in ipairs(g.moves(s)) do if m[1] == 5 and m[2] == 1 then ends[#ends + 1] = m[3] * 10 + m[4] end end
    table.sort(ends)
    check(table.concat(ends, ",") == "21,42,54", "the corner piece slides as far as it can: up to (2,1), diagonally to (4,2) against the neutron, sideways to (5,4) (got " .. table.concat(ends, ",") .. ")")
end
-- the neutron onto your own home row wins at once; onto the other side's row, they win
do
    local s = pos({ "RR.RR", ".....", "..N..", ".....", "BB.BB" }, 1)
    local win, lose = false, false
    for _, m in ipairs(g.moves(s)) do
        if m.n and m.n[1] == 5 then win = true check(m[1] == nil, "a winning neutron move ends the turn") end
        if m.n and m.n[1] == 1 then lose = true end
    end
    check(win and lose, "the neutron can slide down to row 5 or up to row 1")
    local w = g.play(s, { n = { 5, 3 } })
    check(g.over(w) == 1, "the neutron on Blue's home row: Blue wins")
    local l = g.play(s, { n = { 1, 3 } })
    check(g.over(l) == 2, "Blue slid it onto Red's row: Red wins")
end
-- a player who can't move the neutron loses
do
    local s = pos({ "R...R", ".RRR.", ".BNB.", ".BBB.", "....." }, 2)
    check(#g.moves(s) == 0, "Red's neutron is boxed in: no move, so Red loses")
end
-- random games: one neutron, five pieces each, every game ends; the computer moves legally
do
    math.randomseed(23)
    local okc, ended, aiOK = true, 0, true
    for gi = 1, 200 do
        local s = g.new(opt, {})
        for ply = 1, 300 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 20 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 2 })
                local found = false
                for _, x in ipairs(ms) do
                    if x[1] == m[1] and x[2] == m[2] and x[3] == m[3] and x[4] == m[4] and (x.n == nil) == (m.n == nil) and (not x.n or (x.n[1] == m.n[1] and x.n[2] == m.n[2])) then found = true end
                end
                if not found then aiOK = false end
            else m = ms[math.random(#ms)] end
            s = g.play(s, m)
            local c = { 0, 0, 0 }
            for r2 = 1, N do for c2 = 1, N do local v = s.b[r2][c2] if v then c[v] = c[v] + 1 end end end
            if c[1] ~= 5 or c[2] ~= 5 or c[3] ~= 1 then okc = false end
        end
    end
    check(okc, "always one neutron and five pieces each")
    check(ended == 200, "all 200 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
