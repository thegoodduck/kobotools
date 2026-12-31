-- Oware (Abapa) rules: the start, sowing counter-clockwise and skipping the start pit on laps,
-- captures of 2 or 3 going back along the other row, the grand slam that takes nothing, feeding an
-- empty opponent, the end tallies, 48 seeds always, and random and computer games.
-- Run: luajit apps/kt_oware.koplugin/test.lua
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
local g, D, opt = duel("oware")
local function S(pits, turn, store) return { pits = pits, store = store or { 0, 0 }, turn = turn or 1, ply = 10 } end
local function total(s) local t = s.store[1] + s.store[2] for i = 1, 12 do t = t + s.pits[i] end return t end
local function mv(s, i) for _, m in ipairs(g.moves(s)) do if m[1] == i then return m end end end
local function same(a, b) for i = 1, 12 do if a[i] ~= b[i] then return false end end return true end

local s0 = g.new(opt, {})
check(#s0.pits == 12 and total(s0) == 48 and s0.turn == 1, "start: 12 pits of 4 seeds, Blue (bottom) first")
check(#g.moves(s0) == 6, "6 moves from the start")
do
    local s1 = g.play(s0, mv(s0, 1))
    check(same(s1.pits, { 0, 5, 5, 5, 5, 4, 4, 4, 4, 4, 4, 4 }) and s1.turn == 2, "pit 1 sows one seed into pits 2 to 5")
    local s2 = g.play(s0, mv(s0, 6))
    check(same(s2.pits, { 4, 4, 4, 4, 4, 0, 5, 5, 5, 5, 4, 4 }), "pit 6 sows on into the top row (7 to 10)")
    local t = g.play(s1, mv(s1, 12))
    check(t.pits[12] == 0 and t.pits[1] == 1 and t.pits[4] == 6 and t.pits[5] == 5, "Red's pit 12 sows round into Blue's row")
end
-- a lap of 12 or more skips the pit it started from
do
    local s = S({ 0, 0, 12, 0, 0, 0, 1, 1, 1, 1, 1, 1 })
    local nx = g.play(s, mv(s, 3))
    check(nx.pits[3] == 0 and nx.pits[4] == 2, "12 seeds from pit 3: the pit is skipped and the last seed lands in pit 4")
    check(total(nx) == total(s), "no seed lost on a lap")
end
-- capture: the last seed makes 2 or 3; earlier pits of 2 or 3 on that row go too
do
    local s = S({ 0, 0, 0, 0, 0, 3, 2, 1, 2, 0, 5, 0 })
    -- pit 6 (3 seeds): 7 -> 3, 8 -> 2, 9 -> 3: takes 9, 8 and 7
    local nx = g.play(s, mv(s, 6))
    check(nx.store[1] == 8 and nx.pits[7] == 0 and nx.pits[8] == 0 and nx.pits[9] == 0 and nx.pits[11] == 5, "a run of 3, 2, 3 is taken back to Blue's row")
    local u = S({ 0, 0, 0, 0, 0, 3, 2, 4, 2, 0, 5, 0 })
    local ux = g.play(u, mv(u, 6))
    check(ux.store[1] == 3 and ux.pits[9] == 0 and ux.pits[8] == 5 and ux.pits[7] == 3, "a pit of 5 stops the run")
    local w = S({ 0, 0, 0, 0, 0, 2, 0, 4, 0, 0, 5, 0 })
    local wx = g.play(w, mv(w, 6))
    check(wx.store[1] == 0 and wx.pits[8] == 5, "ending on 5 seeds takes nothing")
    local own = S({ 0, 1, 1, 0, 0, 0, 3, 3, 3, 3, 3, 3 })
    local ox = g.play(own, mv(own, 2))
    check(ox.store[1] == 0 and ox.pits[3] == 2, "2 seeds in your own pit are not taken")
    -- Red captures on Blue's row, going back from pit 2 to pit 1, not on into pit 12
    local r = S({ 1, 2, 0, 0, 0, 7, 0, 0, 0, 0, 0, 2 }, 2)
    local rx = g.play(r, mv(r, 12))
    check(rx.store[2] == 5 and rx.pits[1] == 0 and rx.pits[2] == 0 and rx.pits[6] == 7, "Red takes pits 2 and 1 and stops at its own row")
end
-- grand slam: a move that would take every seed of the other side takes nothing
do
    local s = S({ 0, 0, 0, 0, 0, 2, 1, 2, 0, 0, 0, 0 })
    local nx = g.play(s, mv(s, 6))
    check(nx.store[1] == 0 and nx.pits[7] == 2 and nx.pits[8] == 3, "the grand slam is allowed but captures nothing")
    local t = S({ 0, 0, 0, 0, 0, 2, 1, 2, 0, 0, 0, 1 })
    local tx = g.play(t, mv(t, 6))
    check(tx.store[1] == 5 and tx.pits[12] == 1, "with one more seed left over there it is a normal capture")
end
-- feeding: with an empty opponent you must play a move that gives them seeds
do
    local s = S({ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0 })
    local ms = g.moves(s)
    check(#ms == 1 and ms[1][1] == 6, "only pit 6 feeds the empty top row")
    local t = S({ 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 1, { 20, 26 })
    check(#g.moves(t) == 0, "no move can feed Red")
    local u = S({ 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 1, { 22, 24 })
    check(g.over(u) == 0, "unable to feed: Blue takes its 2 seeds, 24-24 is a draw")
    local v = S({ 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 1, { 22, 23 })
    check(g.over(v) == 1, "unable to feed: Blue takes its 3 seeds and wins 25-23")
end
-- the end: 25 seeds win, 24 each is a draw, the move limit gives each side its own row
do
    check(g.over(S({ 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 22, 0 }, 1, { 25, 0 })) == 1, "25 seeds win")
    check(g.over(S({ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 2, { 24, 24 })) == 0, "24 each is a draw")
    local s = S({ 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2 }, 1, { 20, 23 })
    s.ply = 300
    check(g.over(s) == 2, "at the move limit each side keeps its own seeds (23 + 2 beats 20 + 3)")
end
-- random games: always 48 seeds, captures only of 2 or 3, every game ends; the computer moves legally
do
    math.randomseed(5)
    local okSeeds, ended, aiOK = true, 0, true
    for gi = 1, 200 do
        local s = g.new(opt, {})
        for ply = 1, 400 do
            local ms = g.moves(s)
            local r = g.over(s)
            if r then ended = ended + 1 break end
            local m
            if gi % 20 == 0 and ply % 3 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 3 })
                local found = false
                for _, x in ipairs(ms) do if x[1] == m[1] then found = true end end
                if not found then aiOK = false end
            else m = ms[math.random(#ms)] end
            s = g.play(s, m)
            if total(s) ~= 48 then okSeeds = false end
            for i = 1, 12 do if s.pits[i] < 0 then okSeeds = false end end
        end
    end
    check(okSeeds, "48 seeds in every position of 200 random games")
    check(ended == 200, "all 200 games end (" .. ended .. ")")
    check(aiOK, "the computer only picks legal pits")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
