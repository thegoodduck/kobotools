-- Ninuki-renju rules: pair captures in all eight directions (exactly two stones, not one or three,
-- and placing into a flanked gap is safe), several pairs at once, five pairs win (or 7, or off),
-- Black's first stone on the centre (move list and taps), five or more in a row wins, a full board is a draw, the computer takes a win, and random games.
-- Run: luajit apps/kt_ninuki.koplugin/test.lua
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
local R = dofile("apps/kt_ninuki.koplugin/rules.lua")
local g, D, opt = duel("ninuki")
local function S(N, stones, turn, caps, goal)
    local s = R.new(N)
    for _, p in ipairs(stones) do s.b[p[1]][p[2]] = p[3] end
    s.turn = turn or 1
    s.caps = caps or { 0, 0 }
    s.goal = goal or 5
    s.placed = #stones
    return s
end
do
    local s = g.new(opt, {})
    local ms = g.moves(s)
    check(s.n == 15 and s.goal == 5 and s.turn == 1 and #ms == 1 and ms[1][1] == 8 and ms[1][2] == 8,
        "start: empty 15x15, five pairs to win, Black first, and the only first move is the centre")
    local t = g.play(s, ms[1])
    check(#g.moves(t) == 224, "after the centre stone, White may play any of the 224 empty points")
end
-- the first stone: a human tap off the centre is refused with a message, a tap on the centre plays there
for _, N in ipairs({ 13, 15, 19 }) do
    local s = g.new({ n = N, goal = 5 }, {})
    local w, h = 1000, 1100
    local cs = math.floor(math.min(w, h - 70) / N)
    local ox, oy = math.floor((w - cs * (N - 1)) / 2), 70 + math.floor((h - 70 - cs * (N - 1)) / 2)
    local function xy(r, c) return ox + (c - 1) * cs, oy + (r - 1) * cs end
    local said
    local ctx = { info = function(t) said = t end }
    local m = math.ceil(N / 2)
    local x, y = xy(1, 1)
    local r1 = g.tap(s, {}, x, y, w, h, ctx)
    check(r1 == nil and type(said) == "string" and said:find("centre"), N .. "x" .. N .. ": first tap in the corner refused with a message")
    said = nil
    x, y = xy(m, m + 1)
    check(g.tap(s, {}, x, y, w, h, ctx) == nil and said, N .. "x" .. N .. ": first tap next to the centre refused")
    said = nil
    x, y = xy(m, m)
    local r2 = g.tap(s, {}, x, y, w, h, ctx)
    check(type(r2) == "table" and r2[1] == m and r2[2] == m and said == nil, N .. "x" .. N .. ": first tap on the centre plays it")
    local t = g.play(s, r2)
    x, y = xy(1, 1)
    local r3 = g.tap(t, {}, x, y, w, h, ctx)
    check(type(r3) == "table" and r3[1] == 1 and r3[2] == 1 and said == nil, N .. "x" .. N .. ": White's first stone may go anywhere")
    check(R.ai(s, 2)[1] == m and R.ai(s, 2)[2] == m, N .. "x" .. N .. ": the computer opens in the centre too")
end
-- pair captures in all eight directions
for _, d in ipairs(R.DIR8) do
    local s = S(13, { { 7 + d[1], 7 + d[2], 2 }, { 7 + 2 * d[1], 7 + 2 * d[2], 2 }, { 7 + 3 * d[1], 7 + 3 * d[2], 1 } })
    local nx = R.play(s, { 7, 7 })
    check(nx.caps[1] == 1 and not nx.b[7 + d[1]][7 + d[2]] and not nx.b[7 + 2 * d[1]][7 + 2 * d[2]] and #nx.taken == 2,
        "X O O X captures the pair (direction " .. d[1] .. "," .. d[2] .. ")")
end
do
    local one = R.play(S(13, { { 7, 8, 2 }, { 7, 9, 1 } }), { 7, 7 })
    check(one.caps[1] == 0 and one.b[7][8] == 2, "a single stone is not taken")
    local three = R.play(S(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 2 }, { 7, 11, 1 } }), { 7, 7 })
    check(three.caps[1] == 0 and three.b[7][9] == 2, "three in a row are not taken")
    local gap = S(13, { { 7, 6, 1 }, { 7, 9, 1 }, { 7, 8, 2 } }, 2)
    local safe = R.play(gap, { 7, 7 })
    check(safe.b[7][7] == 2 and safe.b[7][8] == 2 and safe.caps[1] == 0, "placing your own stone into a flanked gap is safe")
    local double = R.play(S(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 1 }, { 8, 7, 2 }, { 9, 7, 2 }, { 10, 7, 1 } }), { 7, 7 })
    check(double.caps[1] == 2 and #double.taken == 4, "two pairs at once count as two")
    local edge = R.play(S(13, { { 1, 2, 2 }, { 1, 3, 2 } }), { 1, 1 })
    check(edge.caps[1] == 0, "the board edge is no partner")
end
-- winning by captures
do
    local s = S(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 1 } }, 1, { 4, 0 })
    local nx = R.play(s, { 7, 7 })
    check(R.over(nx) == 1, "the fifth pair wins")
    local s7 = S(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 1 } }, 1, { 4, 0 }, 7)
    check(R.over(R.play(s7, { 7, 7 })) == nil, "with 7 to win, five pairs are not enough")
    local off = S(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 1 } }, 1, { 40, 0 }, 999)
    check(R.over(R.play(off, { 7, 7 })) == nil, "with captures off they never win")
end
-- five (or more) in a row
do
    local s = S(13, { { 5, 1, 2 }, { 5, 2, 2 }, { 5, 3, 2 }, { 5, 4, 2 } }, 2)
    check(R.over(R.play(s, { 5, 5 })) == 2, "five in a row against the edge wins")
    local d = S(13, { { 13, 1, 1 }, { 12, 2, 1 }, { 11, 3, 1 }, { 9, 5, 1 }, { 8, 6, 1 } })
    check(R.over(R.play(d, { 10, 4 })) == 1, "six on a diagonal (filling the middle) wins")
    local four = S(13, { { 5, 1, 2 }, { 5, 2, 2 }, { 5, 3, 2 } }, 2)
    check(R.over(R.play(four, { 5, 4 })) == nil, "four is not a win")
end
-- a full board with no five is a draw: rows XXOOX / OOXXO alternate; the last stone goes where it takes nothing
do
    local N = 5
    local rowsA, rowsB = { 1, 1, 2, 2, 1 }, { 2, 2, 1, 1, 2 }
    local found = false
    for lr = 1, N do for lc = 1, N do
        if not found then
            local s = R.new(N)
            for r = 1, N do for c = 1, N do s.b[r][c] = (r % 2 == 1 and rowsA or rowsB)[c] end end
            local p = s.b[lr][lc]
            s.b[lr][lc] = nil
            s.turn, s.placed = p, N * N - 1
            if #R.captures(s.b, N, lr, lc, p) == 0 then
                found = true
                local last = R.play(s, { lr, lc })
                check(R.over(last) == 0, "the board is full with no five: a draw")
            end
        end
    end end
    check(found, "a quiet last point exists for the full-board test")
end
-- the computer takes a win when one is there
do
    local s = S(15, { { 8, 4, 1 }, { 8, 5, 1 }, { 8, 6, 1 }, { 8, 7, 1 }, { 1, 1, 2 }, { 1, 3, 2 }, { 15, 15, 2 }, { 15, 13, 2 } }, 1)
    local m = R.ai(s, 3)
    check(R.over(R.play(s, m)) == 1, "the computer completes its five")
    local c = S(15, { { 8, 8, 2 }, { 8, 9, 2 }, { 8, 10, 1 }, { 1, 1, 2 }, { 2, 2, 2 }, { 14, 14, 1 } }, 1, { 4, 0 })
    local m2 = R.ai(c, 2)
    check(R.over(R.play(c, m2)) == 1, "and its fifth pair")
end
-- random games: the count of stones matches captures; games end
do
    math.randomseed(47)
    local ended, okc = 0, true
    for gi = 1, 40 do
        local N = ({ 13, 15, 19 })[gi % 3 + 1]
        local s = g.new({ n = N, goal = ({ 5, 7, 999 })[gi % 3 + 1] }, {})
        for ply = 1, N * N + 50 do
            local r = g.over(s)
            if r then ended = ended + 1 break end
            local m
            if gi % 4 == 0 and ply % 5 == 0 then m = g.ai(s, (ply % 3) + 1) else
                local ms = g.moves(s)
                m = ms[math.random(#ms)]
            end
            if s.b[m[1]][m[2]] then okc = false end
            s = g.play(s, m)
            local cnt = 0
            for r2 = 1, N do for c2 = 1, N do if s.b[r2][c2] then cnt = cnt + 1 end end end
            if cnt ~= s.placed - 2 * (s.caps[1] + s.caps[2]) then okc = false end
        end
    end
    check(okc, "stones on the board = stones placed - 2 per pair taken")
    check(ended == 40, "all 40 games end (" .. ended .. ")")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
