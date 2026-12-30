-- Tests for ktleadlight.lua: luajit apps/kt_leadlight.koplugin/test.lua (from the repo root, or anywhere)
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local M = require("ktleadlight")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end
local I, N, SIZE = M.idx, M.N, M.SIZE
local t0 = os.clock()

-- ---------------------------------------------------------------- the RNG stays exact
do
    local r = M.rng(1)
    check(r.next() == 48271 and r.next() == 182605794 and r.next() == 1291394886, "Park-Miller 48271 sequence from 1")
    local MOD = 2147483647
    local function slow(s) -- the same multiply split in 16-bit halves: never leaves exact integers
        local hi, lo = math.floor(s / 65536), s % 65536
        return ((hi * 48271 % MOD) * 65536 % MOD + lo * 48271) % MOD
    end
    local a, b, same = M.rng(2147483646), 2147483646, true
    for _ = 1, 20000 do b = slow(b) if a.next() ~= b then same = false end end
    check(same, "big states multiply exactly")
    local q, inrange = M.rng(12345), true
    for _ = 1, 20000 do local v = q.int(6) if v < 0 or v > 5 or v ~= math.floor(v) then inrange = false end end
    check(inrange, "int(n) is a whole number 0..n-1")
    check(M.rng(0).next() > 0 and M.rng(-5).next() > 0 and M.rng(MOD).next() > 0 and M.rng("x").next() > 0, "odd seeds still work")
end

-- ---------------------------------------------------------------- the day's window
do
    local a, b = M.dailySeed("2026-12-30"), M.dailySeed("2026-12-31")
    check(a == M.dailySeed("2026-12-30") and a ~= b, "the day's seed: same date same window, next day another")
    check(a >= 1 and a < M.MOD and M.dailySeed(nil) >= 1 and M.dailySeed("rubbish") >= 1, "the day's seed is always usable")
    local seen, dup = {}, false
    for d = 1, 28 do
        local s = M.dailySeed(string.format("2027-02-%02d", d))
        if seen[s] then dup = true end
        seen[s] = true
    end
    check(not dup, "a month of days, a month of different windows")
    -- neighbouring days: the first die of each day's first roll is not a pattern
    local T, n = {}, 0
    for d = 0, 3599 do
        local a = M.dice(M.dailySeed(os.date("!%Y-%m-%d", 1798675200 + d * 86400)), 1)[1]
        local b = M.dice(M.dailySeed(os.date("!%Y-%m-%d", 1798675200 + (d + 1) * 86400)), 1)[1]
        T[a * 10 + b] = (T[a * 10 + b] or 0) + 1
        n = n + 1
    end
    local flat = true
    for a = 1, 6 do for b = 1, 6 do local c = T[a * 10 + b] or 0 if c < n / 36 * 0.6 or c > n / 36 * 1.4 then flat = false end end end
    check(flat, "ten years of days: one day's dice say nothing about the next day's")
    check(math.abs(M.mix(5) - M.mix(6)) > 1000 and M.mix(0) >= 1 and M.mix("x") >= 1, "mix spreads neighbours and takes any input")
end

-- ---------------------------------------------------------------- lead lines
do
    local good, kinds, sizes, msg = true, { same = 0, diff = 0, sum = 0 }, {}, ""
    local panelsN = {}
    for seed = 1, 3000 do
        local lay = M.layout(seed)
        local owner, cnt = {}, 0
        for id, p in ipairs(lay.panels) do
            local n = #p.cells
            sizes[n] = (sizes[n] or 0) + 1
            if n < M.PMIN or n > M.PMAX then good, msg = false, "size " .. n end
            kinds[p.kind] = (kinds[p.kind] or 0) + 1
            if p.points ~= M.POINTS[p.kind][n] then good, msg = false, "points" end
            if p.kind == "sum" then
                if type(p.target) ~= "number" or p.target < 2 * n or p.target > 5 * n then good, msg = false, "target" end
            elseif p.target ~= nil then good, msg = false, "target on a non-sum panel" end
            for _, c in ipairs(p.cells) do
                if owner[c] then good, msg = false, "a square in two panels" end
                owner[c] = id
                cnt = cnt + 1
                if lay.pid[c] ~= id then good, msg = false, "pid" end
            end
            -- connected: flood from the first square inside the panel
            local inP, seen, stack, reach = {}, {}, { p.cells[1] }, 0
            for _, c in ipairs(p.cells) do inP[c] = true end
            seen[p.cells[1]] = true
            while #stack > 0 do
                local c = table.remove(stack)
                reach = reach + 1
                for d = 1, 4 do
                    local nb = M.STEP[c][d]
                    if nb and inP[nb] and not seen[nb] then seen[nb] = true stack[#stack + 1] = nb end
                end
            end
            if reach ~= n then good, msg = false, "a panel in two pieces" end
        end
        if cnt ~= SIZE then good, msg = false, "not every square in a panel" end
        local nj, jp = 0, {}
        for c in pairs(lay.jewel) do
            nj = nj + 1
            if jp[lay.pid[c]] then good, msg = false, "two jewels in one panel" end
            jp[lay.pid[c]] = true
        end
        if nj ~= M.JEWELS then good, msg = false, "jewels " .. nj end
        panelsN[#lay.panels] = (panelsN[#lay.panels] or 0) + 1
        if not good then print("seed " .. seed .. ": " .. msg) break end
    end
    check(good, "3000 windows: panels of 2-4 joined squares cover the window once, targets and jewels right")
    local tot = kinds.same + kinds.diff + kinds.sum
    check(kinds.same > tot * 0.28 and kinds.diff > tot * 0.28 and kinds.sum > tot * 0.28, "the three rules come up about equally")
    check((sizes[2] or 0) > 1000 and (sizes[3] or 0) > 1000 and (sizes[4] or 0) > 1000, "panels of 2, 3 and 4 squares all happen")
    local l1, l2 = M.layout(4242), M.layout(4242)
    local same = true
    for c = 1, SIZE do if l1.pid[c] ~= l2.pid[c] then same = false end end
    check(same, "the same seed draws the same lead lines")
    local lo, hi = 99, 0
    for k in pairs(panelsN) do lo, hi = math.min(lo, k), math.max(hi, k) end
    check(lo >= 7 and hi <= 13, "7 to 13 panels in a window (" .. lo .. "-" .. hi .. ")")
end

-- ---------------------------------------------------------------- dice
do
    local faces, ok = { 0, 0, 0, 0, 0, 0 }, true
    for seed = 1, 400 do
        for round = 1, M.ROUNDS do
            local d = M.dice(seed, round)
            if #d ~= M.DICE then ok = false end
            for _, v in ipairs(d) do
                if v < 1 or v > 6 or v ~= math.floor(v) then ok = false else faces[v] = faces[v] + 1 end
            end
        end
    end
    local tot = 400 * M.ROUNDS * M.DICE
    local even = true
    for v = 1, 6 do if faces[v] < tot / 6 * 0.93 or faces[v] > tot / 6 * 1.07 then even = false end end
    check(ok, "three dice of 1-6 every round")
    check(even, "every face comes up about a sixth of the time")
    -- dice in round k and k+1 are not tied to each other (a first-die pair table close to even)
    local pairsT, n = {}, 0
    for seed = 1, 600 do
        for round = 1, M.ROUNDS - 1 do
            local a, b = M.dice(seed, round)[1], M.dice(seed, round + 1)[1]
            pairsT[a * 10 + b] = (pairsT[a * 10 + b] or 0) + 1
            n = n + 1
        end
    end
    local flat = true
    for a = 1, 6 do for b = 1, 6 do local c = pairsT[a * 10 + b] or 0 if c < n / 36 * 0.8 or c > n / 36 * 1.2 then flat = false end end end
    check(flat, "one round's dice say nothing about the next")
    -- the dice don't depend on what you do
    local s = M.new(777)
    local a = M.play(s, { d = 1, l = 2, t = 0, lt = 0, c = next(M.lineCells(s.g, s.dice[2])) and (function()
        local t = {} for c in pairs(M.lineCells(s.g, s.dice[2])) do t[#t + 1] = c end table.sort(t) return t[1] end)() })
    local b = M.play(s, M.choose(s))
    check(a and b and table.concat(a.dice, ",") == table.concat(b.dice, ",")
        and table.concat(a.dice, ",") == table.concat(M.dice(777, 2), ","), "the next roll is the same whatever you play")
end

-- ---------------------------------------------------------------- panels and glow on a hand-made grid
do
    local g = {}
    for i = 1, SIZE do g[i] = 0 end
    local same = { kind = "same", cells = { 1, 2, 3 }, points = 9 }
    local diff = { kind = "diff", cells = { 6, 7, 8 }, points = 4 }
    local sum = { kind = "sum", cells = { 11, 12 }, target = 9, points = 3 }
    check(M.panel(g, same) == "open" and M.panel(g, diff) == "open" and M.panel(g, sum) == "open", "empty panels are open")
    g[1], g[2] = 4, 4
    check(M.panel(g, same) == "open", "same: two alike, still open")
    g[3] = 4
    check(M.panel(g, same) == "good", "same: three alike, good")
    g[3] = 5
    check(M.panel(g, same) == "broken", "same: one different, broken")
    g[6], g[7] = 2, 5
    check(M.panel(g, diff) == "open", "diff: two different, open")
    g[8] = 2
    check(M.panel(g, diff) == "broken", "diff: a repeat, broken")
    g[8] = 6
    check(M.panel(g, diff) == "good", "diff: three different, good")
    g[11] = 2
    check(M.panel(g, sum) == "broken", "sum 9: 2 so far can't reach it (2 + 6 = 8)")
    g[11] = 3
    check(M.panel(g, sum) == "open", "sum 9: 3 then a 6 can make it")
    g[12] = 6
    local st, f, sm = M.panel(g, sum)
    check(st == "good" and f == 2 and sm == 9, "sum 9: 3 + 6, good")
    g[12] = 5
    check(M.panel(g, sum) == "broken", "sum 9: 3 + 5, broken")
    g[11], g[12] = 1, 0
    local big = { kind = "sum", cells = { 11, 12, 13 }, target = 6, points = 6 }
    g[11] = 5
    check(M.panel(g, big) == "broken", "sum 6 over three: 5 leaves 1 for two squares, broken")
    g[11] = 4
    check(M.panel(g, big) == "open", "sum 6 over three: 4 leaves 1 + 1")
end
do
    local g = {}
    for i = 1, SIZE do g[i] = 0 end
    g[11] = 5
    check(M.panel(g, { kind = "sum", cells = { 11, 12 }, target = 12, points = 3 }) == "broken", "sum 12: 5 can't be topped up")
end
do
    -- glow: same colours touching across a lead line only
    local lay = { pid = {} }
    for i = 1, SIZE do lay.pid[i] = 1 end
    lay.pid[2], lay.pid[7] = 2, 2
    local g = {}
    for i = 1, SIZE do g[i] = 0 end
    g[1], g[2] = 3, 3 -- across a line: glows
    g[6], g[7] = 4, 4 -- across a line: glows
    g[11], g[12] = 5, 5 -- same panel: no glow
    g[3] = 3 -- 2 and 3 across: glows
    check(M.glow(g, lay) == 3, "glow counts pairs across lead lines only (" .. M.glow(g, lay) .. ")")
end

-- ---------------------------------------------------------------- lines
do
    local g = {}
    for i = 1, SIZE do g[i] = 0 end
    local set, n = M.lineCells(g, 3), 0
    for c in pairs(set) do
        n = n + 1
        local x, y = M.xy(c)
        if x ~= 3 and y ~= 3 then n = -99 end
    end
    check(n == 9, "line 3: row 3 and column 3, nine squares")
    n = 0
    for _ in pairs(M.lineCells(g, 6)) do n = n + 1 end
    check(n == SIZE, "a 6 lets the glass go anywhere")
    for k = 1, N do g[I(k, 2)] = 1 g[I(2, k)] = 1 end
    n = 0
    for _ in pairs(M.lineCells(g, 2)) do n = n + 1 end
    check(n == SIZE - 9, "a full line lets the glass go anywhere empty")
end

-- ---------------------------------------------------------------- moves
do
    local s = M.new(31337)
    local cross = {}
    for c in pairs(M.lineCells(s.g, s.dice[2])) do cross[#cross + 1] = c end
    table.sort(cross)
    local c = cross[1]
    check(not M.play(s, { d = 1, l = 1, c = c }), "one die can't do both jobs")
    check(not M.play(s, { d = 1, l = 2, t = 2, c = c }), "a tint is one step")
    check(not M.play(s, { d = 1, l = 2, t = 0.5, c = c }), "a tint is a whole step")
    check(not M.play(s, { d = 4, l = 2, c = c }) and not M.play(s, { d = 1, l = 0, c = c }), "only the three dice")
    check(not M.play(s, { d = 1, l = 2, c = 0 }) and not M.play(s, { d = 1, l = 2, c = 26 }) and not M.play(s, { d = 1, l = 2, c = "3" }), "squares 1-25 only")
    check(not M.play(s, "move") and not M.play(s, nil), "a move is a table")
    -- a square off the line
    local off
    local set = M.lineCells(s.g, s.dice[2])
    for i = 1, SIZE do if not set[i] then off = i break end end
    if s.dice[2] ~= 6 then check(off and not M.play(s, { d = 1, l = 2, c = off }), "the glass goes in its line") end
    local t = M.play(s, { d = 1, l = 2, c = c })
    check(t and t.g[c] == s.dice[1] and t.round == 2 and t.tints == s.tints + (M.layout(s.seed).jewel[c] and 1 or 0), "a plain move sets the colour die's glass")
    check(s.g[c] == 0 and s.round == 1, "playing leaves the old state alone")
    check(t and not M.play(t, { d = 1, l = 2, c = c }), "a filled square takes no more glass")
    -- tints: spend, can't overspend, no wrapping past 1 or 6
    local z = M.new(31337)
    z.dice = { 6, 1, 3 }
    check(not M.play(z, { d = 1, t = 1, l = 3, c = I(1, 3) }), "6 can't be tinted up")
    check(not M.play(z, { d = 2, t = -1, l = 3, c = I(1, 3) }), "1 can't be tinted down")
    local u = M.play(z, { d = 1, t = -1, l = 2, lt = 1, c = I(2, 5) })
    check(u and u.g[I(2, 5)] == 5 and u.tints == z.tints - 2 + (M.layout(z.seed).jewel[I(2, 5)] and 1 or 0), "two tints: 6 down to 5, line 1 up to 2")
    z.tints = 1
    check(not M.play(z, { d = 1, t = -1, l = 2, lt = 1, c = I(2, 5) }), "no tint without one in hand")
    z.tints = 0
    check(M.play(z, { d = 3, l = 1, c = I(1, 1) }) ~= nil, "no tint needed, none in hand: fine")
    -- jewels earn a tint, up to the most you can hold
    local lay = M.layout(z.seed)
    local jc = next(lay.jewel)
    z.dice = { 2, 6, 6 }
    z.tints = M.MAX_TINTS
    local j = M.play(z, { d = 1, l = 2, c = jc })
    check(j and j.tints == M.MAX_TINTS, "a jewel can't take you past " .. M.MAX_TINTS .. " tints")
    z.tints = 1
    j = M.play(z, { d = 1, l = 2, c = jc })
    check(j and j.tints == 2, "a jewel square earns a tint")
end

-- ---------------------------------------------------------------- score on a made-up end
do
    local s = M.new(9)
    local lay = M.layout(9)
    -- fill every panel to keep its rule: same -> all 1s; diff -> 1,2,3,4; sum -> split the target
    for _, p in ipairs(lay.panels) do
        if p.kind == "same" then for _, c in ipairs(p.cells) do s.g[c] = 1 end
        elseif p.kind == "diff" then for k, c in ipairs(p.cells) do s.g[c] = k end
        else
            local left, n = p.target, #p.cells
            for k, c in ipairs(p.cells) do
                local rest = n - k
                local v = math.min(6, left - rest)
                s.g[c] = v
                left = left - v
            end
        end
    end
    s.over, s.tints = true, 3
    local sc, parts = M.score(s)
    local want = 0
    for _, p in ipairs(lay.panels) do want = want + p.points end
    check(parts.good == #lay.panels and parts.panels == want, "every panel kept: all their points")
    check(sc == parts.panels + parts.glow + 3 and parts.tints == 3, "tints count at the end")
    s.over = false
    check(select(2, M.score(s)).tints == 0, "tints count only at the end")
    check(M.ribbon(0) == nil and M.ribbon(M.RIBBONS[1][2]) == M.RIBBONS[1][1] and M.ribbon(999) == M.RIBBONS[3][1], "ribbons")
end

-- ---------------------------------------------------------------- saving
do
    local s = M.new(2024, "2026-12-30")
    for _ = 1, 5 do s = M.play(s, M.choose(s)) end
    local r = M.restore(M.save(s))
    check(r and r.round == s.round and r.tints == s.tints and r.daily == "2026-12-30" and table.concat(r.g, ",") == table.concat(s.g, ",")
        and table.concat(r.dice, ",") == table.concat(s.dice, ",") and r.last and r.last[1] == s.last[1], "save and restore")
    local function bad(fn, what)
        local t = M.save(s)
        fn(t)
        local ok, res = pcall(M.restore, t)
        check(ok and res == nil, "a damaged save is refused: " .. what)
    end
    bad(function(t) t.seed = "x" end, "seed a string")
    bad(function(t) t.seed = 0 end, "seed 0")
    bad(function(t) t.seed = 1.5 end, "seed a fraction")
    bad(function(t) t.round = 0 end, "round 0")
    bad(function(t) t.round = M.ROUNDS + 2 end, "round too big")
    bad(function(t) t.tints = -1 end, "tints below 0")
    bad(function(t) t.tints = 0 / 0 end, "tints NaN")
    bad(function(t) t.tints = M.MAX_TINTS + 1 end, "too many tints")
    bad(function(t) t.g = "grid" end, "grid a string")
    bad(function(t) t.g[3] = 7 end, "a colour 7")
    bad(function(t) t.g[25] = nil end, "a square missing")
    bad(function(t) local k = 1 while t.g[k] ~= 0 do k = k + 1 end t.g[k] = 2 end, "one more piece than rounds")
    bad(function(t) t.over = true end, "over when it isn't")
    bad(function(t) t.daily = 5 end, "daily a number")
    bad(function(t) t.daily = "yesterday" end, "daily not a date")
    check(M.restore(nil) == nil and M.restore("x") == nil and M.restore({}) == nil, "nothing to restore")
    local t = M.save(s)
    t.last = { "x" }
    check(M.restore(t) and M.restore(t).last == nil, "a damaged last move is just dropped")
    -- random damage never throws
    local rr, threw = M.rng(5), false
    local junk = { "x", -1, 0, 1e300, 0 / 0, true, {}, 3.5, 7 }
    for _ = 1, 3000 do
        local d = M.save(s)
        local keys = { "seed", "round", "tints", "over", "daily", "last" }
        for _ = 1, 1 + rr.int(3) do
            if rr.int(2) == 0 then d[keys[1 + rr.int(#keys)]] = junk[1 + rr.int(#junk)]
            else d.g[1 + rr.int(SIZE + 2)] = junk[1 + rr.int(#junk)] end
        end
        local ok, res = pcall(M.restore, d)
        if not ok then threw = true print(res) break end
        if res then
            -- whatever comes back must be playable
            local okp = pcall(function() if not res.over then M.play(res, M.choose(res)) end end)
            if not okp then threw = true break end
        end
    end
    check(not threw, "3000 randomly damaged saves: never an error")
end

-- ---------------------------------------------------------------- bots: thousands of games
local function playOut(seed, pick, rr)
    local s = M.new(seed)
    local ok, why = true, nil
    while not s.over do
        local m = pick(s, rr)
        local t, err = M.play(s, m)
        if not t then return nil, "illegal move: " .. tostring(err) end
        local filled = SIZE - M.empties(t)
        if filled ~= t.round - 1 or t.tints < 0 or t.tints > M.MAX_TINTS then ok, why = false, "counts" end
        s = t
    end
    if s.round ~= M.ROUNDS + 1 then ok, why = false, "ended at round " .. s.round end
    local sc, parts = M.score(s)
    if sc ~= parts.panels + parts.glow + parts.tints or sc < 0 then ok, why = false, "score" end
    if not ok then return nil, why end
    return sc, parts
end
local function stats(name, n, pick)
    local rr = M.rng(4321)
    local sc, sum, rib, err = {}, 0, { 0, 0, 0 }, nil
    local good, broken = 0, 0
    for g = 1, n do
        local okc, v, parts = pcall(playOut, 100 + g * 7919, pick, rr)
        if not okc or not v then err = tostring(parts or v) break end
        sc[#sc + 1] = v
        sum = sum + v
        good, broken = good + parts.good, broken + parts.broken
        local _, k = M.ribbon(v)
        for i = 1, k do rib[i] = rib[i] + 1 end
    end
    check(err == nil, name .. ": " .. n .. " games without an error " .. (err or ""))
    if err then return 0, { 0, 0, 0 } end
    table.sort(sc)
    local mean = sum / n
    print(string.format("%-8s %5d games: mean %.1f, middle %d, lowest %d, best %d; panels kept %.1f, broken %.1f; bronze %d%% silver %d%% gold %d%%",
        name, n, mean, sc[math.ceil(n / 2)], sc[1], sc[n], good / n, broken / n,
        math.floor(100 * rib[1] / n + 0.5), math.floor(100 * rib[2] / n + 0.5), math.floor(100 * rib[3] / n + 0.5)))
    return mean, { rib[1] / n, rib[2] / n, rib[3] / n }
end
local rmean, rrib = stats("random", 3000, function(s, rr) return M.randomMove(s, rr.int) end)
-- a hasty player: the first (colour, line) that comes to mind, then the best square for it
local function hasty(s, rr)
    local ch = M.choices(s)
    local m = ch[1 + rr.int(#ch)]
    local lay, g, best, bv = M.layout(s.seed), s.g, nil, -1e9
    for c in pairs(M.lineCells(g, m.lv)) do
        g[c] = m.v
        local v = M.value(g, lay, s.tints - m.cost, M.ROUNDS - s.round) + c * 1e-6
        g[c] = 0
        if v > bv then bv, best = v, c end
    end
    return { d = m.d, t = m.t, l = m.l, lt = m.lt, c = best }
end
local hmean, hrib = stats("hasty", 400, hasty)
local gmean, grib = stats("careful", 250, function(s) return M.choose(s) end)
check(gmean > hmean + 5 and hmean > rmean + 5, "thinking pays: careful > hasty > random")
check(rrib[1] < 0.02, "random play almost never gets a ribbon")
check(grib[1] > 0.85 and grib[3] > 0.05 and grib[3] < 0.5, "the careful bot: bronze nearly always, gold now and then")
check(hrib[1] > 0.05 and hrib[1] < 0.9, "a hasty player gets bronze sometimes")

print(string.format("%.1f s", os.clock() - t0))
print(checks .. " checks, " .. fails .. " failed")
os.exit(fails == 0 and 0 or 1)
