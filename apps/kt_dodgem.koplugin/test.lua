-- Dodgem rules: the start on each board, the directions each side may drive, driving off the far
-- edge, never reversing, losing by blocking the opponent in, winning by getting every car off; a full
-- solve of the 3x3 game finds a first-player win (as Berlekamp, Conway and Guy report), and random games.
-- Run: luajit apps/kt_dodgem.koplugin/test.lua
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
local g, D, opt = duel("dodgem")
local function S(N, cars, turn, left)
    local b = {}
    for r = 1, N do b[r] = {} end
    for _, p in ipairs(cars) do b[p[1]][p[2]] = p[3] end
    return { b = b, n = N, turn = turn or 1, left = left or { N - 1, N - 1 }, ply = 0 }
end
local function list(s)
    local t = {}
    for _, m in ipairs(g.moves(s)) do t[#t + 1] = m[1] .. m[2] .. ">" .. m[3] .. m[4] end
    table.sort(t)
    return table.concat(t, " ")
end

for _, N in ipairs({ 3, 4, 5 }) do
    local s = g.new({ n = N }, {})
    local c = { 0, 0 }
    for r = 1, N do for cc = 1, N do local v = s.b[r][cc] if v then c[v] = c[v] + 1 end end end
    check(c[1] == N - 1 and c[2] == N - 1 and s.b[N][1] == nil and s.b[1][1] == 1 and s.b[N][N] == 2, N .. "x" .. N .. ": " .. (N - 1) .. " cars each, the corner empty")
end
check(list(g.new({ n = 3 }, {})) == "11>12 21>22 21>31", "3x3 start: Blue has 3 moves")
-- directions: Blue right, up, down (never left); Red up, left, right (never down)
do
    check(list(S(3, { { 2, 2, 1 } })) == "22>12 22>23 22>32", "a Blue car drives right, up or down")
    check(list(S(3, { { 2, 2, 2 } }, 2)) == "22>12 22>21 22>23", "a Red car drives up, left or right")
    check(list(S(3, { { 2, 3, 1 } })) == "23>00 23>13 23>33", "Blue drives off the right edge")
    check(list(S(3, { { 1, 2, 2 } }, 2)) == "12>00 12>11 12>13", "Red drives off the top edge")
    local s = S(3, { { 2, 3, 1 }, { 3, 3, 2 } }, 1, { 1, 2 })
    local nx
    for _, m in ipairs(g.moves(s)) do if m[3] == 0 then nx = g.play(s, m) end end
    check(nx and nx.left[1] == 0 and g.over(nx) == 1, "the last Blue car off: Blue wins")
end
-- blocking the opponent completely loses
do
    -- Red's car at (2,2) with Blue cars above and to its left: it can still go right
    local s = S(3, { { 2, 2, 2 }, { 1, 2, 1 }, { 2, 1, 1 } }, 2, { 2, 1 })
    check(#g.moves(s) == 1, "Red can only go right")
    -- a third Blue car on (2,3) shuts it in: Blue, who just moved, loses
    local t = S(4, { { 2, 2, 2 }, { 1, 2, 1 }, { 2, 1, 1 }, { 2, 3, 1 } }, 2, { 3, 1 })
    check(#g.moves(t) == 0 and g.over(t) == 2, "Red left with no move: Blue blocked it in, so Red wins")
end
-- the 3x3 game solved: the first player (Blue) wins with best play
do
    local function key(s)
        local t = {}
        for r = 1, s.n do for c = 1, s.n do t[#t + 1] = s.b[r][c] or 0 end end
        return table.concat(t) .. s.turn .. s.left[1] .. s.left[2]
    end
    local s0 = g.new({ n = 3 }, {})
    local states, q, h = { [key(s0)] = {} }, { s0 }, 1
    while h <= #q do
        local s = q[h]; h = h + 1
        local e = states[key(s)]
        s.ply = 0
        local r = g.over(s)
        if r then e.val = (r == s.turn) and 1 or -1 else
            e.kids = {}
            for _, m in ipairs(g.moves(s)) do
                local c = g.play(s, m); c.ply = 0
                local k = key(c)
                if not states[k] then states[k] = {}; q[#q + 1] = c end
                e.kids[#e.kids + 1] = k
            end
        end
    end
    local changed = true
    while changed do
        changed = false
        for _, e in pairs(states) do
            if not e.val then
                local anyLoss, allWin = false, true
                for _, ck in ipairs(e.kids) do
                    local v = states[ck].val
                    if v == -1 then anyLoss = true end
                    if v ~= 1 then allWin = false end
                end
                if anyLoss then e.val = 1; changed = true elseif allWin then e.val = -1; changed = true end
            end
        end
    end
    check(states[key(s0)].val == 1, "3x3 Dodgem is a first-player win (" .. #q .. " positions)")
end
-- random and computer games on every board end, cars never overlap
do
    math.randomseed(53)
    local ended, aiOK, okc = 0, true, true
    for gi = 1, 90 do
        local N = gi % 3 + 3
        local s = g.new({ n = N }, {})
        for ply = 1, 400 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 6 == 0 and ply % 2 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 4 })
                local found = false
                for _, x in ipairs(ms) do if x[1] == m[1] and x[2] == m[2] and x[3] == m[3] and x[4] == m[4] then found = true end end
                if not found then aiOK = false end
            else m = ms[math.random(#ms)] end
            s = g.play(s, m)
            local c = { 0, 0 }
            for r2 = 1, N do for c2 = 1, N do local v = s.b[r2][c2] if v then c[v] = c[v] + 1 end end end
            if c[1] ~= s.left[1] or c[2] ~= s.left[2] then okc = false end
        end
    end
    check(okc, "cars on the board always match the cars still to go")
    check(ended == 90, "all 90 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
