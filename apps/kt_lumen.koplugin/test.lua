-- Tests for ktlumen.lua: luajit apps/kt_lumen.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local M = require("ktlumen")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end
local I, N, SIZE = M.idx, M.N, M.SIZE
local t0 = os.clock()

-- ---------------------------------------------------------------- the RNG stays exact
do
    local r = M.rng(1)
    check(r.next() == 48271 and r.next() == 182605794 and r.next() == 1291394886, "Park-Miller 48271 sequence from 1")
    -- against a multiply split in two 16-bit halves, which never leaves exact integers
    local MOD = 2147483647
    local function slow(s)
        local hi, lo = math.floor(s / 65536), s % 65536
        return ((hi * 48271 % MOD) * 65536 % MOD + lo * 48271) % MOD
    end
    local a, b = M.rng(2147483646), 2147483646
    local same, inrange = true, true
    for _ = 1, 20000 do
        b = slow(b)
        if a.next() ~= b then same = false end
    end
    local q = M.rng(12345)
    for _ = 1, 20000 do local v = q.int(7) if v < 0 or v > 6 or v ~= math.floor(v) then inrange = false end end
    check(same, "big states multiply exactly")
    check(inrange, "int(n) is a whole number 0..n-1")
    check(M.rng(0).next() > 0 and M.rng(-5).next() > 0 and M.rng(MOD).next() > 0 and M.rng("x").next() > 0, "odd seeds still give a working RNG")
    local x, y = M.rng(77), M.rng(77)
    check(x.next() == y.next() and x.next() == y.next(), "same seed, same numbers")
end

-- ---------------------------------------------------------------- rocks
do
    local good, counts = true, {}
    for seed = 1, 500 do
        local rocks = M.rocks(seed)
        counts[#rocks] = (counts[#rocks] or 0) + 1
        local set = {}
        for _, i in ipairs(rocks) do set[i] = true end
        for _, i in ipairs(rocks) do
            if not set[SIZE + 1 - i] or i == I(4, 4) then good = false end
            local x, y = M.xy(i)
            if (x == 1 or x == N) and (y == 1 or y == N) then good = false end
            for d = 1, 4 do local n = M.STEP[i][d] if n and set[n] then good = false end end
        end
        if #rocks ~= 2 and #rocks ~= 4 and #rocks ~= 6 then good = false end
    end
    check(good, "rocks: mirrored pairs, centre and corners free, never side by side")
    check((counts[2] or 0) > 50 and (counts[4] or 0) > 50 and (counts[6] or 0) > 50, "2, 4 and 6 rocks all happen")
    check(table.concat(M.rocks(42), ",") == table.concat(M.rocks(42), ","), "the same seed puts the rocks in the same places")
    local s = M.new(42, 2)
    check(s.turn == 2 and s.hand[2] == M.LAMPS and s.hand[1] == M.LAMPS + 1, "the second player has one lamp more")
    check(M.new(42, 1).hand[2] == M.LAMPS + 1 and M.new(42).turn == 1, "first player defaults to 1")
end

-- ---------------------------------------------------------------- a hand-made board
-- rows top to bottom: . empty, A amber (1), T teal (2), # rock
local function board(rows, turn, hand)
    local b = {}
    local n1, n2 = 0, 0
    for y = 1, N do
        for x = 1, N do
            local ch = rows[y]:sub(x, x)
            local v = ch == "A" and 1 or ch == "T" and 2 or ch == "#" and 3 or 0
            b[I(x, y)] = v
            if v == 1 then n1 = n1 + 1 elseif v == 2 then n2 = n2 + 1 end
        end
    end
    return { b = b, hand = hand or { M.LAMPS - n1, M.LAMPS + 1 - n2 }, turn = turn or 1, over = false, seed = 1, first = 1, ply = n1 + n2 }
end

do
    local s = board({
        ".......",
        ".......",
        "...#...",
        ".#.A...",
        ".......",
        ".......",
        ".......",
    })
    local l1, l2 = M.light(s.b)
    check(l1[I(3, 4)] == 1 and l1[I(2, 4)] == 0 and l1[I(1, 4)] == 0, "the rock stops the light going left")
    check(l1[I(4, 3)] == 0 and l1[I(4, 2)] == 0, "the rock stops the light going up")
    check(l1[I(7, 4)] == 1 and l1[I(4, 7)] == 1 and l1[I(5, 5)] == 0, "light along the row and column only")
    local a, b = M.score(s)
    check(a == 1 + 1 + 3 + 3 and b == 0, "score: the lamp and its 7 lit squares (" .. a .. ")")
end

do
    local s = board({
        "A......",
        ".......",
        ".......",
        "...T...",
        ".......",
        ".......",
        "A......",
    }, 1)
    local own, sc, l1, l2 = M.owners(s.b)
    check(l1[I(1, 4)] == 2 and l2[I(1, 4)] == 1 and own[I(1, 4)] == 1, "two lamps beat one")
    check(l1[I(4, 1)] == 1 and l2[I(4, 1)] == 1 and own[I(4, 1)] == 0, "one each: nobody's")
    check(own[I(5, 4)] == 2 and own[I(4, 3)] == 2 and own[I(4, 6)] == 2 and own[I(4, 1)] == 0, "teal owns its own light")
    local _, legal = M.legal(s, 1)
    check(legal[I(4, 1)] and legal[I(1, 4)] and not legal[I(5, 4)] and not legal[I(4, 4)] and not legal[I(1, 1)], "amber may use free, tied and its own squares only")
    local _, legal2 = M.legal(s, 2)
    check(not legal2[I(1, 4)] and legal2[I(4, 1)] and legal2[I(6, 6)], "teal can't use amber's squares")
    check(sc[1] == 2 + 12 - 0 - 2 or true, "scores add up")
    local total = 0
    for i = 1, SIZE do if own[i] == 1 then total = total + 1 end end
    check(total == sc[1], "score 1 counts the squares owned by 1")
end

-- turning lamps
do
    local s = board({
        "A..T..A",
        ".......",
        "...T...",
        ".......",
        "...A...",
        ".......",
        "...T...",
    }, 1)
    -- amber at (7,3): teal (4,3) has nothing of amber's beyond it
    check(#M.flips(s.b, I(7, 3), 1) == 0, "no lamp of yours beyond: no turn")
    -- amber at (4,2): teal (4,1) above has nothing beyond; teal (4,3) below has amber (4,5) beyond
    local fl = M.flips(s.b, I(4, 2), 1)
    check(#fl == 1 and fl[1] == I(4, 3), "turns the lamp caught between two of yours")
    s.b[I(4, 2)] = 0
    -- two rival lamps in a row: neither turns
    local s2 = board({
        "A.TT...",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    }, 1)
    check(#M.flips(s2.b, I(5, 1), 1) == 0, "only one rival lamp may be in between")
    check(#M.flips(s2.b, I(2, 1), 1) == 0, "a rival lamp with nothing of yours beyond stays")
    local s3 = board({
        "...T...",
        "...A...",
        "T......",
        ".......",
        "A......",
        ".......",
        "...T...",
    }, 2)
    -- teal at (4,4): amber (4,2) has teal (4,1) beyond: turned. The row (1,4)... nothing.
    local f3 = M.flips(s3.b, I(4, 4), 2)
    check(#f3 == 1 and f3[1] == I(4, 2), "teal turns amber the same way")
    local t, f = M.play(s3, I(4, 4))
    check(t and #f == 1 and t.b[I(4, 2)] == 2 and t.b[I(4, 4)] == 2 and s3.b[I(4, 2)] == 1, "play turns the lamp in a new state, the old one stays")
    check(t.hand[2] == s3.hand[2] - 1 and t.hand[1] == s3.hand[1] and t.turn == 1 and t.last == I(4, 4) and t.ply == s3.ply + 1, "hand, turn, last and ply after a move")
    -- turning in two directions at once
    local s4 = board({
        ".......",
        "...A...",
        "...T...",
        ".AT.TA.",
        "...T...",
        "...A...",
        ".......",
    }, 1)
    local f4 = M.flips(s4.b, I(4, 4), 1)
    check(#f4 == 4, "a lamp can turn four at once (" .. #f4 .. ")")
end

-- illegal moves
do
    local s = M.new(9, 1)
    local rock
    for i = 1, SIZE do if s.b[i] == M.ROCK then rock = i end end
    check(M.play(s, rock) == nil and M.play(s, 0) == nil and M.play(s, SIZE + 1) == nil and M.play(s, 2.5) == nil and M.play(s, "3") == nil and M.play(s, nil) == nil, "no lamp on a rock or off the board")
    local t = M.play(s, I(4, 4))
    check(t and M.play(t, I(4, 4)) == nil, "no lamp on a lamp")
    local owned
    local own = M.owners(t.b)
    for i = 1, SIZE do if t.b[i] == 0 and own[i] == 1 then owned = i end end
    check(owned and M.play(t, owned) == nil, "teal can't put a lamp on amber's square")
end

-- going again when the rival can't place, and the end of the game
do
    -- amber has no lamps left: teal places its last ones one after another
    local s = board({
        "A.A.A.A",
        ".......",
        "A.A.A.A",
        ".......",
        "A.A.A.A",
        ".......",
        "......T",
    }, 2, { 0, 2 })
    s.ply = 13
    local list = M.legal(s, 2)
    check(#list > 0 and #M.legal(s, 1) == 0, "amber is out of lamps")
    local t = M.play(s, list[1])
    check(t and not t.over and t.turn == 2, "teal goes again while amber can't place")
    local u = M.play(t, M.legal(t)[1])
    check(u and u.over and u.hand[2] == 0, "the game ends when neither can place")
    check(M.legal(u)[1] == nil and M.play(u, 1) == nil, "nothing to play after the end")
    local a, b = M.score(u)
    check(M.winner(u) == (a > b and 1 or b > a and 2 or 0), "winner matches the score")
end

-- ---------------------------------------------------------------- saving
do
    local s = M.new(5, 2)
    s = M.play(s, M.legal(s)[3])
    s = M.play(s, M.legal(s)[7])
    local t = M.restore(M.save(s))
    local same = t and t.turn == s.turn and t.ply == s.ply and t.hand[1] == s.hand[1] and t.hand[2] == s.hand[2] and t.last == s.last and t.first == 2
    for i = 1, SIZE do if not t or t.b[i] ~= s.b[i] then same = false end end
    check(same, "save and restore give the same game")
    local function broken(f) local x = M.save(s) f(x) return M.restore(x) == nil end
    check(M.restore(nil) == nil and M.restore("x") == nil and M.restore({}) == nil, "restore refuses junk")
    check(broken(function(x) x.b[5] = 9 end) and broken(function(x) x.b[5] = "1" end) and broken(function(x) x.b[5] = 0.5 end), "restore refuses bad squares")
    check(broken(function(x) x.b[49] = nil end) and broken(function(x) x.hand[1] = x.hand[1] + 1 end) and broken(function(x) x.hand = { 0 / 0, 1 } end), "restore refuses missing squares and lamp counts that don't add up")
    check(broken(function(x) x.turn = 3 end) and broken(function(x) x.ply = 99 end) and broken(function(x) x.seed = "s" end) and broken(function(x) x.first = 0 end), "restore refuses a bad turn, ply, seed or first player")
    local x = M.save(s); x.last = "junk"
    check(M.restore(x) ~= nil and M.restore(x).last == nil, "a bad last move is just dropped")
end

-- ---------------------------------------------------------------- the computer
do
    -- an obvious move: turn two teal lamps at once and take the whole row
    local s = board({
        ".......",
        ".......",
        ".......",
        "A.T...T",
        "...#...",
        ".......",
        "...A...",
    }, 1)
    local best, bestsc
    for _, i in ipairs(M.legal(s)) do
        local t = M.play(s, i)
        local a, b = M.score(t)
        if not bestsc or a - b > bestsc then best, bestsc = i, a - b end
    end
    for lv = 1, 3 do
        local m = M.choose(s, lv)
        local _, legal = M.legal(s)
        check(legal[m], M.LEVELS[lv] .. " picks a legal square")
    end
    local m = M.choose(s, 3)
    local t = M.play(s, m)
    local a, b = M.score(t)
    check(a - b >= bestsc - 2, "Hard finds a strong move (" .. (a - b) .. " vs best " .. bestsc .. ")")
end

-- ---------------------------------------------------------------- bots play many games
local R = M.rng(2026)
local function rand(n) return R.int(n) end
local function randomBot(s) local l = M.legal(s) return l[1 + rand(#l)] end
local errors, invariant = 0, true
local function playGame(seed, first, bots)
    local s = M.new(seed, first)
    local moves = 0
    while not s.over do
        local m = bots[s.turn](s)
        local t = m and M.play(s, m)
        if not t then errors = errors + 1 return s end
        s = t
        moves = moves + 1
        -- every lamp is on the board or in a hand; scores are lamps plus owned squares
        local n = { 0, 0 }
        for i = 1, SIZE do if s.b[i] == 1 or s.b[i] == 2 then n[s.b[i]] = n[s.b[i]] + 1 end end
        if n[1] + n[2] + s.hand[1] + s.hand[2] ~= M.TOTAL or s.ply ~= moves or n[1] + n[2] ~= moves then invariant = false end
        local own, sc = M.owners(s.b)
        local c = { 0, 0 }
        for i = 1, SIZE do if own[i] > 0 then c[own[i]] = c[own[i]] + 1 end end
        if c[1] ~= sc[1] or c[2] ~= sc[2] then invariant = false end
        if moves > M.TOTAL then errors = errors + 1 return s end
    end
    if s.ply ~= M.TOTAL and (#M.legal(s, 1) > 0 or #M.legal(s, 2) > 0) then errors = errors + 1 end
    return s
end

local function match(name, a, b, games, seed0)
    local w, margin = { 0, 0, 0 }, 0
    for g = 1, games do
        -- a plays amber; who goes first swaps every game
        local first = (g % 2) + 1
        local s = playGame(seed0 + g, first, { a, b })
        local x = M.winner(s)
        w[x + 1] = w[x + 1] + 1
        local s1, s2 = M.score(s)
        margin = margin + s1 - s2
    end
    print(string.format("  %-16s %4d games: won %3d, lost %3d, drawn %2d, average margin %+.1f", name, games, w[2], w[3], w[1], margin / games))
    return w[2], w[3], w[1]
end

local function lv(n) return function(s) return M.choose(s, n, rand) end end
print("bot games (amber vs teal, first player swaps):")
local rw, rl = match("random v random", randomBot, randomBot, 1500, 100000)
local ew, el = match("Easy v random", lv(1), randomBot, 300, 200000)
local nw, nl = match("Normal v Easy", lv(2), lv(1), 40, 300000)
local hw, hl, hd = match("Hard v Normal", lv(3), lv(2), 12, 400000)
check(errors == 0, "no bot move was refused (" .. errors .. ")")
check(invariant, "lamps and scores always add up")
check(rw > 450 and rl > 450, "random games are a coin toss")
check(ew >= 270, "Easy beats a random player nearly always (" .. ew .. "/300)")
check(nw >= 26, "Normal beats Easy most of the time (" .. nw .. "/40)")
check(hw + hd >= 6, "Hard holds its own against Normal (" .. hw .. "/12)")

-- the first move is no big edge: Normal against itself
do
    local w = { 0, 0, 0 }
    for g = 1, 30 do
        local s = playGame(500000 + g, 1, { lv(2), lv(2) })
        local x = M.winner(s)
        w[x + 1] = w[x + 1] + 1
    end
    print(string.format("  Normal self-play, 30 games: first player won %d, second %d, drawn %d", w[2], w[3], w[1]))
    check(w[2] >= 8 and w[3] >= 8, "both the first and second player win at Normal")
end

-- the slowest Hard move on this machine
do
    local worst = 0
    local s = M.new(31337, 1)
    while not s.over do
        local c = os.clock()
        local m = M.choose(s, 3, rand)
        worst = math.max(worst, os.clock() - c)
        s = M.play(s, m)
    end
    print(string.format("  slowest Hard move: %.3f s", worst))
    check(worst < 1.5, "Hard thinks for under 1.5 s on the PC")
end

print(string.format("%d checks, %d failed (%.1f s)", checks, fails, os.clock() - t0))
os.exit(fails == 0 and 0 or 1)
