-- Connect6 rules: Black's single opening stone then two stones a turn, six (or more) in a row in every
-- direction and at the edges, five is not enough, a win with the first stone of a turn ends it,
-- the computer finishes a six and blocks one, and random games on every board size.
-- Run: luajit apps/kt_connect6.koplugin/test.lua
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
local g, D, opt = duel("connect6")
local function S(N, stones, turn, left)
    local b = {}
    for r = 1, N do b[r] = {} end
    for _, p in ipairs(stones) do b[p[1]][p[2]] = p[3] end
    return { b = b, n = N, turn = turn or 1, left = left or 2, placed = #stones + 1 }
end

do
    local s = g.new(opt, {})
    check(s.n == 15 and s.left == 1 and s.turn == 1 and #g.moves(s) == 225, "start: empty 15x15, Black places one stone")
    local a = g.play(s, { 8, 8 })
    check(a.turn == 2 and a.left == 2, "then White places two")
    local b = g.play(a, { 1, 1 })
    check(b.turn == 2 and b.left == 1, "White's second stone")
    local c = g.play(b, { 1, 2 })
    check(c.turn == 1 and c.left == 2 and c.placed == 3, "then Black places two")
end
-- six in a row in every direction, also against the edges and corners; five is not enough
do
    local N = 13
    for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }) do
        for _, start in ipairs({ { 1, 1 }, { 1, N }, { N - 5, 1 }, { 4, 6 } }) do
            local st = {}
            local okLine = true
            for k = 0, 5 do
                local r, c = start[1] + d[1] * k, start[2] + d[2] * k
                if r < 1 or r > N or c < 1 or c > N then okLine = false end
                st[#st + 1] = { r, c, 1 }
            end
            if okLine then
                local last = table.remove(st)
                local s = S(N, st, 1, 1)
                local five = g.play(S(N, { st[1], st[2], st[3], st[4] }, 1, 1), { st[5][1], st[5][2] })
                check(g.over(five) == nil, "five in a row is not a win")
                local six = g.play(s, { last[1], last[2] })
                check(g.over(six) == 1, "six in a row wins (" .. d[1] .. "," .. d[2] .. " from " .. start[1] .. "," .. start[2] .. ")")
            end
        end
    end
    local over7 = S(13, { { 5, 1, 2 }, { 5, 2, 2 }, { 5, 3, 2 }, { 5, 5, 2 }, { 5, 6, 2 }, { 5, 7, 2 } }, 2, 1)
    check(g.over(g.play(over7, { 5, 4 })) == 2, "seven in a row (an overline) wins too")
    local first = S(13, { { 5, 1, 1 }, { 5, 2, 1 }, { 5, 3, 1 }, { 5, 4, 1 }, { 5, 5, 1 } }, 1, 2)
    local w = g.play(first, { 5, 6 })
    check(g.over(w) == 1, "a six made with the first stone of a turn wins at once")
end
-- the computer: completes a six, and blocks a five with two open ends
do
    local s = S(15, { { 8, 4, 1 }, { 8, 5, 1 }, { 8, 6, 1 }, { 8, 7, 1 }, { 1, 1, 2 }, { 1, 3, 2 }, { 15, 15, 2 } }, 1, 2)
    local m = g.ai(s, 3)
    local s2 = g.play(s, m)
    local m2 = g.ai(s2, 3)
    check(g.over(g.play(s2, m2)) == 1, "with four in a row and two stones, the computer makes six")
    local t = S(15, { { 3, 3, 2 }, { 3, 4, 2 }, { 3, 5, 2 }, { 3, 6, 2 }, { 3, 7, 2 }, { 10, 10, 1 }, { 11, 11, 1 } }, 1, 2)
    local a = g.ai(t, 3)
    local t2 = g.play(t, a)
    local b2 = g.ai(t2, 3)
    local t3 = g.play(t2, b2)
    local blocked = t3.b[3][2] == 1 and t3.b[3][8] == 1
    check(blocked, "facing an open five, the computer blocks both ends")
end
-- random games on each board, the computer playing some stones: stones only on empty points, games end
do
    math.randomseed(43)
    local ended, okc = 0, true
    for gi = 1, 30 do
        local N = ({ 13, 15, 19 })[gi % 3 + 1]
        local s = g.new({ n = N }, {})
        for ply = 1, N * N + 5 do
            local r = g.over(s)
            if r then ended = ended + 1 break end
            local m
            if gi % 3 == 0 and ply % 4 == 0 then m = g.ai(s, (ply % 3) + 1) else
                local ms = g.moves(s)
                m = ms[math.random(#ms)]
            end
            if s.b[m[1]][m[2]] then okc = false end
            local cnt = 0
            s = g.play(s, m)
            for r2 = 1, N do for c2 = 1, N do if s.b[r2][c2] then cnt = cnt + 1 end end end
            if cnt ~= s.placed then okc = false end
        end
    end
    check(okc, "every stone goes on an empty point; the count matches")
    check(ended == 30, "all 30 games end (" .. ended .. ")")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
