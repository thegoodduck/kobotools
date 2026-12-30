-- Leadlight rules: a dice-drafting window of coloured glass. Pure Lua, no KOReader; used by app.lua and test.lua.
--
-- The window is a 5 x 5 grid split by lead lines into panels of 2 to 4 squares. Every panel has a rule:
--   same  (=)   every piece of glass in it is the same colour
--   diff  (≠)   every piece is a different colour
--   sum   (Σn)  the numbers on its pieces add up to exactly n
-- Each round three dice are rolled. Give two of them a job: one is the COLOUR of the glass (1 ruby,
-- 2 amber, 3 gold, 4 green, 5 blue, 6 violet), the other the LINE it goes in: the row or the column of
-- that number (a 6, or a line with no empty square left, lets it go anywhere). Set the glass in an
-- empty square of that line. A tint (you start with two) moves a die one step up or down first;
-- setting glass on a jewel square (◆) earns a tint back. There are 18 rounds for 25 squares, so
-- choose which panels to finish.
-- Score: a finished panel that keeps its rule scores the points shown on it; an unfinished or broken
-- one scores nothing. Each pair of same-coloured pieces touching across a lead line glows: 1 point.
-- Every tint left at the end: 1 point.
local M = {}

M.N = 5
M.SIZE = M.N * M.N
M.DICE = 3
M.ROUNDS = 18
M.START_TINTS = 2
M.MAX_TINTS = 5
M.JEWELS = 3
M.PMIN, M.PMAX = 2, 4
local N, SIZE = M.N, M.SIZE

M.POINTS = {
    same = { [2] = 4, [3] = 9, [4] = 15, [5] = 22 },
    diff = { [2] = 2, [3] = 4, [4] = 7, [5] = 11 },
    sum = { [2] = 3, [3] = 6, [4] = 10, [5] = 14 },
}
M.KINDS = { "same", "diff", "sum" }
-- ribbons for a finished window (from the bots in test.lua: a careful player gets bronze most games)
M.RIBBONS = { { "Bronze", 30 }, { "Silver", 40 }, { "Gold", 50 } }

-- ---------------------------------------------------------------- seeded RNG (exact in doubles)
-- Park-Miller "minimal standard" with multiplier 48271: state * 48271 < 2^47, so no rounding.
local MOD = 2147483647
M.MOD = MOD
function M.rng(seed)
    local s = math.floor(tonumber(seed) or 1) % MOD
    if s <= 0 then s = s + MOD - 1 end
    local r = {}
    function r.next() s = (s * 48271) % MOD return s end
    function r.int(n) return math.floor(r.next() / MOD * n) end -- 0..n-1
    function r.state() return s end
    return r
end

-- a b mod MOD without leaving exact integers (b split in 16-bit halves)
local function mulmod(a, b)
    local hi, lo = math.floor(b / 65536), b % 65536
    return ((a * hi % MOD) * 65536 % MOD + a * lo) % MOD
end
-- scrambles a seed so that neighbouring seeds (days, say) give unrelated streams: the generator alone
-- is linear, so seeds n and n+1 would start streams that move in step
function M.mix(x)
    x = math.floor(tonumber(x) or 1) % MOD
    local y = (mulmod(x, x) + 7 * x + 12345) % MOD
    y = (mulmod(y, y) + x) % MOD
    return y > 0 and y or 1
end

-- the seed of the day's window: the same for everybody on that date ("YYYY-MM-DD")
function M.dailySeed(ymd)
    local y, m, d = tostring(ymd or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    local n = y and (tonumber(y) * 10000 + tonumber(m) * 100 + tonumber(d)) or 1
    return M.mix(n + 1000003)
end

-- ---------------------------------------------------------------- geometry
function M.idx(x, y) return (y - 1) * N + x end
function M.xy(i) return (i - 1) % N + 1, math.floor((i - 1) / N) + 1 end
local DX = { 0, 1, 0, -1 }
local DY = { -1, 0, 1, 0 }
local STEP = {}
for i = 1, SIZE do
    STEP[i] = {}
    local x, y = M.xy(i)
    for d = 1, 4 do
        local nx, ny = x + DX[d], y + DY[d]
        if nx >= 1 and nx <= N and ny >= 1 and ny <= N then STEP[i][d] = M.idx(nx, ny) end
    end
end
M.STEP = STEP

-- ---------------------------------------------------------------- the window's lead lines
-- Panels grow from the first free square to a random size of 2 to 4; a square left alone joins a
-- neighbouring panel that has room. Rules go round in turn (so each kind comes up about equally),
-- shuffled; a sum panel's target is 2..5 times its size. Three jewels sit in three different panels.
local function makeLayout(seed)
    local r = M.rng(M.mix(seed))
    for _ = 1, 500 do
        local pid, panels = {}, {}
        for c = 1, SIZE do
            if not pid[c] then
                local id = #panels + 1
                local want = M.PMIN + r.int(M.PMAX - M.PMIN + 1)
                local cells = { c }
                pid[c] = id
                while #cells < want do
                    local fr, seen = {}, {}
                    for _, x in ipairs(cells) do
                        for d = 1, 4 do
                            local n = STEP[x][d]
                            if n and not pid[n] and not seen[n] then seen[n] = true fr[#fr + 1] = n end
                        end
                    end
                    if #fr == 0 then break end
                    table.sort(fr)
                    local n = fr[1 + r.int(#fr)]
                    pid[n] = id
                    cells[#cells + 1] = n
                end
                panels[id] = { cells = cells }
            end
        end
        -- a lone square joins a neighbour with room
        local ok = true
        for id, p in ipairs(panels) do
            if #p.cells == 1 then
                local c = p.cells[1]
                local opts, seen = {}, {}
                for d = 1, 4 do
                    local n = STEP[c][d]
                    local q = n and pid[n]
                    if q and q ~= id and not seen[q] and #panels[q].cells < M.PMAX then seen[q] = true opts[#opts + 1] = q end
                end
                if #opts == 0 then ok = false break end
                table.sort(opts)
                local q = opts[1 + r.int(#opts)]
                table.insert(panels[q].cells, c)
                pid[c] = q
                p.cells = {}
            end
        end
        if ok then
            local out = {}
            for _, p in ipairs(panels) do
                if #p.cells > 0 then table.sort(p.cells) out[#out + 1] = p end
            end
            table.sort(out, function(a, b) return a.cells[1] < b.cells[1] end)
            local P = #out
            pid = {}
            for id, p in ipairs(out) do for _, c in ipairs(p.cells) do pid[c] = id end end
            -- the rules
            local kinds = {}
            for i = 1, P do kinds[i] = M.KINDS[(i - 1) % 3 + 1] end
            for i = P, 2, -1 do local j = 1 + r.int(i) kinds[i], kinds[j] = kinds[j], kinds[i] end
            for id, p in ipairs(out) do
                p.kind = kinds[id]
                local n = #p.cells
                if p.kind == "sum" then p.target = 2 * n + r.int(3 * n + 1) end
                p.points = M.POINTS[p.kind][n]
            end
            -- jewels
            local order = {}
            for i = 1, P do order[i] = i end
            for i = P, 2, -1 do local j = 1 + r.int(i) order[i], order[j] = order[j], order[i] end
            local jewel = {}
            for k = 1, math.min(M.JEWELS, P) do
                local p = out[order[k]]
                jewel[p.cells[1 + r.int(#p.cells)]] = true
            end
            return { pid = pid, panels = out, jewel = jewel }
        end
    end
    error("leadlight: no layout") -- never happens (test.lua tries thousands of seeds)
end

local layCache, layCount = {}, 0
function M.layout(seed)
    local l = layCache[seed]
    if not l then
        if layCount > 200 then layCache, layCount = {}, 0 end
        l = makeLayout(seed)
        layCache[seed] = l
        layCount = layCount + 1
    end
    return l
end

-- ---------------------------------------------------------------- dice
-- The dice of every round come from one stream of the seed, so a window's rolls are the same
-- whatever you do: the day's window gives everybody the same dice.
function M.dice(seed, round)
    local r = M.rng(M.mix(M.mix(seed) + 1))
    for _ = 1, M.DICE * (round - 1) do r.next() end
    local d = {}
    for k = 1, M.DICE do d[k] = 1 + r.int(6) end
    return d
end

-- ---------------------------------------------------------------- state
function M.new(seed, daily)
    local g = {}
    for i = 1, SIZE do g[i] = 0 end
    seed = math.floor(tonumber(seed) or 1) % MOD
    if seed <= 0 then seed = seed + MOD - 1 end
    local s = { seed = seed, g = g, round = 1, tints = M.START_TINTS, over = false, daily = daily }
    s.dice = M.dice(seed, 1)
    return s
end

local function copy(s)
    local g = {}
    for i = 1, SIZE do g[i] = s.g[i] end
    return { seed = s.seed, g = g, round = s.round, tints = s.tints, over = s.over, daily = s.daily, dice = s.dice, last = s.last }
end

function M.empties(s)
    local n = 0
    for i = 1, SIZE do if s.g[i] == 0 then n = n + 1 end end
    return n
end

-- ---------------------------------------------------------------- panels and score
-- state of panel p on grid g: "open", "good" (full and keeps its rule) or "broken"; and its filled count, sum
function M.panel(g, p)
    local n = #p.cells
    local filled, sum, seen, dup, first, mixed = 0, 0, {}, false, nil, false
    for _, c in ipairs(p.cells) do
        local v = g[c]
        if v > 0 then
            filled = filled + 1
            sum = sum + v
            if seen[v] then dup = true end
            seen[v] = true
            if first and v ~= first then mixed = true end
            first = first or v
        end
    end
    local left = n - filled
    local broken
    if p.kind == "same" then broken = mixed
    elseif p.kind == "diff" then broken = dup
    else broken = sum + left > p.target or sum + 6 * left < p.target end
    if broken then return "broken", filled, sum end
    if left == 0 then return "good", filled, sum end
    return "open", filled, sum
end

-- pairs of same-coloured glass touching across a lead line
function M.glow(g, lay)
    local n = 0
    for i = 1, SIZE do
        local v = g[i]
        if v > 0 then
            for d = 2, 3 do -- right and down: each pair once
                local j = STEP[i][d]
                if j and g[j] == v and lay.pid[j] ~= lay.pid[i] then n = n + 1 end
            end
        end
    end
    return n
end

-- the score so far: finished good panels + glow (+ tints, counted only when the window is done)
function M.score(s)
    local lay = M.layout(s.seed)
    local panels, good, broken = 0, 0, 0
    for _, p in ipairs(lay.panels) do
        local st = M.panel(s.g, p)
        if st == "good" then panels = panels + p.points good = good + 1
        elseif st == "broken" then broken = broken + 1 end
    end
    local glow = M.glow(s.g, lay)
    local tints = s.over and s.tints or 0
    return panels + glow + tints, { panels = panels, glow = glow, tints = tints, good = good, broken = broken, count = #lay.panels }
end

function M.ribbon(score)
    local name, k = nil, 0
    for i, r in ipairs(M.RIBBONS) do if score >= r[2] then name, k = r[1], i end end
    return name, k
end

-- ---------------------------------------------------------------- moves
-- A move takes two dice: one gives the colour of the glass, the other the line it goes in: the row
-- or the column of that number (a 6, or a line with no empty square left, lets it go anywhere).
-- A tint moves either die one step up or down first (1 to 6, no wrapping).
-- move = { d = colour die, t = its tint (-1/0/1), l = line die, lt = its tint, c = square }

-- the squares a line value lets you use (a set), given the grid
function M.lineCells(g, lv)
    local set, any = {}, false
    if lv >= 1 and lv <= N then
        for k = 1, N do
            local a, b = M.idx(k, lv), M.idx(lv, k)
            if g[a] == 0 then set[a] = true any = true end
            if g[b] == 0 then set[b] = true any = true end
        end
    end
    if not any then for i = 1, SIZE do if g[i] == 0 then set[i] = true end end end
    return set
end

-- returns the new state and the number of tints earned, or nil and a reason
function M.play(s, m)
    if s.over then return nil, "over" end
    if type(m) ~= "table" then return nil, "move" end
    local d, t, l, lt, c = m.d, m.t or 0, m.l, m.lt or 0, m.c
    if type(d) ~= "number" or not s.dice[d] or type(l) ~= "number" or not s.dice[l] or d == l then return nil, "die" end
    if (t ~= -1 and t ~= 0 and t ~= 1) or (lt ~= -1 and lt ~= 0 and lt ~= 1) then return nil, "tint" end
    if math.abs(t) + math.abs(lt) > s.tints then return nil, "tints" end
    local v, lv = s.dice[d] + t, s.dice[l] + lt
    if v < 1 or v > 6 or lv < 1 or lv > 6 then return nil, "value" end
    if type(c) ~= "number" or c ~= math.floor(c) or c < 1 or c > SIZE or s.g[c] ~= 0 then return nil, "square" end
    if not M.lineCells(s.g, lv)[c] then return nil, "line" end
    local lay = M.layout(s.seed)
    local n = copy(s)
    local earned = lay.jewel[c] and 1 or 0
    n.g[c] = v
    n.last = { c }
    n.tints = math.min(M.MAX_TINTS, s.tints - math.abs(t) - math.abs(lt) + earned)
    n.round = s.round + 1
    n.over = M.empties(n) == 0 or n.round > M.ROUNDS
    n.dice = n.over and s.dice or M.dice(n.seed, n.round)
    return n, earned
end

-- every distinct (colour, line) choice: { d, t, v, l, lt, lv, cost }, dupes of the same values and cost dropped
function M.choices(s)
    local out, seen = {}, {}
    for d = 1, M.DICE do
        for l = 1, M.DICE do
            if l ~= d then
                for t = -1, 1 do
                    for lt = -1, 1 do
                        local v, lv, cost = s.dice[d] + t, s.dice[l] + lt, math.abs(t) + math.abs(lt)
                        if v >= 1 and v <= 6 and lv >= 1 and lv <= 6 and cost <= s.tints then
                            local key = (v * 10 + lv) * 10 + cost
                            if not seen[key] then
                                seen[key] = true
                                out[#out + 1] = { d = d, t = t, v = v, l = l, lt = lt, lv = lv, cost = cost }
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------- the helper (hint and test bot)
-- a guess at what a panel will be worth in the end
local function estimate(g, p)
    local st, filled, sum = M.panel(g, p)
    if st == "broken" then return 0 end
    if st == "good" then return p.points end
    local n = #p.cells
    local left = n - filled
    local q
    if p.kind == "same" then
        q = filled == 0 and 0.62 or 0.5
        return p.points * q ^ left * (filled == 0 and 0.8 or 1)
    elseif p.kind == "diff" then
        local v = 1
        for k = 0, left - 1 do v = v * math.min(0.96, (6 - filled - k) / 6 + 0.3) end
        return p.points * v
    else
        local need = p.target - sum
        if left == 1 then return p.points * 0.55 end
        local mid = 3.5 * left
        local off = math.abs(need - mid) / (2.5 * left)
        return p.points * (0.72 - 0.25 * off) ^ (left - 1) * 0.6
    end
end

-- rounds = the rounds still to come after this one: a panel needing more squares than that is lost
local function value(g, lay, tints, rounds)
    local v, open, need = 0, 0, 0
    for _, p in ipairs(lay.panels) do
        local st, filled = M.panel(g, p)
        local left = #p.cells - filled
        if st == "good" then v = v + p.points
        elseif st == "open" and left <= rounds then
            open = open + estimate(g, p)
            need = need + left
        end
    end
    if need > rounds then open = open * (rounds / need) ^ 0.7 end
    return v + open + M.glow(g, lay) + tints * 0.9
end
M.value = value

-- the best move by that guess
function M.choose(s)
    if s.over then return nil end
    local lay = M.layout(s.seed)
    local g = s.g
    local best, bv = nil, -1e9
    local cells = {}
    for _, m in ipairs(M.choices(s)) do
        local set = cells[m.lv]
        if not set then
            set = {}
            for c in pairs(M.lineCells(g, m.lv)) do set[#set + 1] = c end
            table.sort(set)
            cells[m.lv] = set
        end
        for _, c in ipairs(set) do
            g[c] = m.v
            local v = value(g, lay, math.min(M.MAX_TINTS, s.tints - m.cost + (lay.jewel[c] and 1 or 0)), M.ROUNDS - s.round)
            g[c] = 0
            if v > bv then bv, best = v, { d = m.d, t = m.t, l = m.l, lt = m.lt, c = c } end
        end
    end
    return best
end

-- a random legal move (for the soak test)
function M.randomMove(s, rand)
    local ch = M.choices(s)
    local m = ch[1 + rand(#ch)]
    local set = {}
    for c in pairs(M.lineCells(s.g, m.lv)) do set[#set + 1] = c end
    table.sort(set)
    return { d = m.d, t = m.t, l = m.l, lt = m.lt, c = set[1 + rand(#set)] }
end

-- ---------------------------------------------------------------- saving
function M.save(s)
    local g = {}
    for i = 1, SIZE do g[i] = s.g[i] end
    return { seed = s.seed, g = g, round = s.round, tints = s.tints, over = s.over, daily = s.daily, last = s.last }
end

-- a saved game back, every field checked (nil when it doesn't hold together)
function M.restore(t)
    if type(t) ~= "table" or type(t.g) ~= "table" then return nil end
    local function int(v, lo, hi) return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi end
    if not int(t.seed, 1, MOD - 1) or not int(t.round, 1, M.ROUNDS + 1) or not int(t.tints, 0, M.MAX_TINTS) then return nil end
    local g, filled = {}, 0
    for i = 1, SIZE do
        if not int(t.g[i], 0, 6) then return nil end
        g[i] = t.g[i]
        if g[i] > 0 then filled = filled + 1 end
    end
    if filled ~= t.round - 1 then return nil end
    local over = filled == SIZE or t.round > M.ROUNDS
    if (t.over == true) ~= over then return nil end
    local daily = nil
    if type(t.daily) == "string" and t.daily:match("^%d%d%d%d%-%d%d%-%d%d$") then daily = t.daily
    elseif t.daily ~= nil then return nil end
    local s = { seed = t.seed, g = g, round = t.round, tints = t.tints, over = over, daily = daily }
    s.dice = M.dice(s.seed, s.round)
    if type(t.last) == "table" then
        local l = {}
        if int(t.last[1], 1, SIZE) and g[t.last[1]] > 0 then l[1] = t.last[1] end
        if #l > 0 then s.last = l end
    end
    return s
end

return M
