-- Prowl rules: a turn-based stealth puzzle. Slip past lantern-carrying guards on a 7 x 9 grid,
-- pick up every gem and leave by the door. Guards follow fixed routes, so every heist is a
-- planning puzzle; a breadth-first solver proves each generated heist can be done and gives par.
-- No KOReader code here (test.lua runs it under plain LuaJIT).
local P = {}

P.W, P.H = 7, 9
P.N = P.W * P.H
P.HEISTS = 24
-- directions: 1 north, 2 east, 3 south, 4 west (0 = wait)
P.DX = { [0] = 0, 0, 1, 0, -1 }
P.DY = { [0] = 0, -1, 0, 1, 0 }
P.DIRNAME = { [0] = "wait", "north", "east", "south", "west" }

local function idx(x, y) return (y - 1) * P.W + x end
local function xy(i) return (i - 1) % P.W + 1, math.floor((i - 1) / P.W) + 1 end
P.idx, P.xy = idx, xy

-- neighbour of cell i in direction d, or nil off the board
local function stepXY(i, d)
    local x, y = xy(i)
    x, y = x + P.DX[d], y + P.DY[d]
    if x < 1 or y < 1 or x > P.W or y > P.H then return nil end
    return idx(x, y)
end
-- (worked out once for every square, as the solver and the greedy thief ask a lot)
local TNEW = (pcall(require, "table.new")) and require("table.new") or function() return {} end
local STEP = {}
for d = 0, 4 do STEP[d] = {} for i = 1, P.N do STEP[d][i] = stepXY(i, d) or false end end
function P.step(i, d)
    local t = STEP[d]
    local b = t and t[i]
    if b ~= nil then return b or nil end
    return stepXY(i, d)
end

-- direction from cell a to an adjacent cell b (0 if the same, nil if not adjacent)
function P.dirTo(a, b)
    if a == b then return 0 end
    if STEP[1][a] ~= nil then
        for d = 1, 4 do if STEP[d][a] == b then return d end end
        return nil
    end
    for d = 1, 4 do if P.step(a, d) == b then return d end end
    return nil
end

-- Park-Miller generator: the product stays below 2^53, so doubles keep it exact
local function rng(r)
    r.v = r.v * 48271 % 2147483647
    return r.v
end
local function rnd(r, n) return math.floor(rng(r) / 65536) % n + 1 end

local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end
local function lcm(a, b) return a / gcd(a, b) * b end

-- ---------------------------------------------------------------- cells
-- cells is a string: '#' wall, '.' floor, 'h' hedge (walkable, hides you from lanterns), 'E' door
function P.cell(lv, i) return lv.cells:sub(i, i) end
function P.walkable(lv, i)
    -- a table of open squares, made again whenever lv.cells is not the string it was made from
    local wk = lv.wk
    if not wk or lv.wkcells ~= lv.cells then
        wk = {}
        for k = 1, P.N do wk[k] = lv.cells:sub(k, k) ~= "#" end
        lv.wk, lv.wkcells = wk, lv.cells
    end
    return wk[i] == true
end

-- ---------------------------------------------------------------- guards
-- patrol: walks its path to the end and back; loop: walks round a closed path;
-- sentry: stands still and turns through its list of directions.
function P.period(g)
    if g.kind == "patrol" then return 2 * #g.path - 2 end
    if g.kind == "loop" then return #g.path end
    return #g.dirs
end

local function pathIndex(g, t)
    local L = #g.path
    if g.kind == "loop" then return t % L + 1 end
    local k = t % (2 * L - 2)
    if k <= L - 1 then return k + 1 end
    return 2 * L - 1 - k
end

-- where guard g stands at time t, and which way it faces (towards its next step)
function P.guardAt(g, t)
    if g.kind == "sentry" then return g.pos, g.dirs[t % #g.dirs + 1] end
    local a = g.path[pathIndex(g, t)]
    local b = g.path[pathIndex(g, t + 1)]
    return a, P.dirTo(a, b)
end

-- the squares lit at time t: lit[i] = guard number (a guard's own square and up to lv.range
-- squares in front of it, stopped by walls)
function P.lit(lv, t)
    lv.litc = lv.litc or {}
    local k = t % lv.period
    if lv.litc[k] then return lv.litc[k] end
    local lit, on = {}, {}
    for n, g in ipairs(lv.guards) do
        local p, f = P.guardAt(g, t)
        on[p] = n
        lit[p] = lit[p] or n
        local c = p
        for _ = 1, lv.range do
            c = P.step(c, f)
            if not c or not P.walkable(lv, c) then break end
            lit[c] = lit[c] or n
        end
    end
    lv.litc[k] = { lit = lit, on = on }
    return lv.litc[k]
end

-- would stepping onto square b at time t (arriving at t + 1) get you caught? Returns the reason.
function P.danger(lv, b, t)
    local now, nxt = P.lit(lv, t), P.lit(lv, t + 1)
    if now.on[b] then return "walked into a guard", now.on[b] end
    if nxt.on[b] then return "a guard walked into you", nxt.on[b] end
    if P.cell(lv, b) ~= "h" then
        if now.lit[b] then return "stepped into a lantern's light", now.lit[b] end
        if nxt.lit[b] then return "a guard turned the lantern on you", nxt.lit[b] end
    end
    return nil
end

-- every square that is unsafe to step onto at time t (cached per point in the guards' cycle)
function P.unsafe(lv, t)
    lv.unsafec = lv.unsafec or {}
    local k = t % lv.period
    local u = lv.unsafec[k]
    if not u then
        -- the same test as P.danger, straight from the two light maps
        u = {}
        local now, nxt = P.lit(lv, k), P.lit(lv, k + 1)
        local non, non2, nlit, nlit2 = now.on, nxt.on, now.lit, nxt.lit
        local cells = lv.cells
        for b = 1, P.N do
            local ch = cells:byte(b)
            if ch ~= 35 then -- '#'
                if non[b] or non2[b] or (ch ~= 104 and (nlit[b] or nlit2[b])) then u[b] = true end -- 104 'h'
            end
        end
        lv.unsafec[k] = u
    end
    return u
end

-- The same unsafe squares for every point in the guards' cycle at once, in one flat table:
-- U[k * 64 + b] is true when stepping onto b at time k gets you caught. Built straight from
-- the guards' places and lanterns (what P.lit and P.danger use), for the solver and the greedy
-- thief, which ask this thousands of times.
function P.unsafeAll(lv)
    if lv.uall and lv.uallcells == lv.cells then return lv.uall end
    local per, range, cells = lv.period, lv.range, lv.cells
    P.walkable(lv, 1) -- makes lv.wk
    local wk = lv.wk
    -- for each point k in the cycle: the squares guards stand on, and the squares they light
    local ON, LIT = {}, {}
    for k = 0, per - 1 do
        local on, lit = {}, {}
        for _, g in ipairs(lv.guards) do
            local p, f = P.guardAt(g, k)
            on[#on + 1] = p
            lit[#lit + 1] = p
            local st = STEP[f]
            local c = p
            for _ = 1, range do
                c = st[c]
                if not c or not wk[c] then break end
                lit[#lit + 1] = c
            end
        end
        ON[k], LIT[k] = on, lit
    end
    local U = TNEW(per * 64, 0)
    for k = 0, per - 1 do
        local k2 = (k + 1) % per
        local base = k * 64
        local on, on2, lit, lit2 = ON[k], ON[k2], LIT[k], LIT[k2]
        for j = 1, #on do U[base + on[j]] = true end
        for j = 1, #on2 do U[base + on2[j]] = true end
        for j = 1, #lit do local c = lit[j]; if cells:byte(c) ~= 104 then U[base + c] = true end end -- 104 'h'
        for j = 1, #lit2 do local c = lit2[j]; if cells:byte(c) ~= 104 then U[base + c] = true end end
    end
    lv.uall, lv.uallcells = U, cells
    return U
end

-- ---------------------------------------------------------------- play
function P.newGame(lv)
    return { pos = lv.start, t = 0, mask = 0, moves = 0, state = "play", hints = 0 }
end

function P.allGems(lv) return 2 ^ #lv.gems - 1 end
function P.gemsLeft(lv, s)
    local n = 0
    for k = 1, #lv.gems do if math.floor(s.mask / 2 ^ (k - 1)) % 2 == 0 then n = n + 1 end end
    return n
end
function P.hasGem(lv, s, k) return math.floor(s.mask / 2 ^ (k - 1)) % 2 == 1 end

-- move (d = 1..4) or wait (d = 0). Returns true if a turn passed, or false and why not.
function P.move(lv, s, d)
    if s.state ~= "play" then return false, "over" end
    local b = d == 0 and s.pos or P.step(s.pos, d)
    if not P.walkable(lv, b) then return false, "wall" end
    local why, g = P.danger(lv, b, s.t)
    s.pos, s.t, s.moves = b, s.t + 1, s.moves + 1
    if why then s.state, s.why, s.by = "caught", why, g return true end
    for k, gi in ipairs(lv.gems) do if gi == b and not P.hasGem(lv, s, k) then s.mask = s.mask + 2 ^ (k - 1) end end
    if P.cell(lv, b) == "E" and s.mask == P.allGems(lv) then s.state = "won" end
    return true
end

function P.stars(lv, moves, hints)
    if (hints or 0) > 0 then return 1 end
    if moves <= lv.par then return 3 end
    if moves <= lv.par + math.max(3, math.floor(lv.par / 4)) then return 2 end
    return 1
end

-- ---------------------------------------------------------------- solver
-- Breadth-first search over (square, gems held, time mod period). Returns the shortest list of
-- moves to win from (pos, t, mask), or nil. With noguards, guards are ignored (for "detour").
-- maxlen (optional): give up (nil) when every way out is longer than that; a shorter answer is
-- the same one the full search finds, since the search meets positions in the same order.
local STAMP, VIS, PREV, PDIR, QC, QM, QK = 0, {}, {}, {}, {}, {}, {}
function P.solve(lv, pos, t, mask, noguards, maxlen)
    pos, t, mask = pos or lv.start, t or 0, mask or 0
    local per = noguards and 1 or lv.period
    local NM = 2 ^ #lv.gems
    local full = NM - 1
    -- neighbours (index 1 = stay) of every walkable square
    local nb = lv.nb
    if not nb then
        nb = {}
        P.walkable(lv, 1) -- makes lv.wk
        local wk = lv.wk
        for c = 1, P.N do
            if wk[c] then
                local t1 = { c }
                for d = 1, 4 do local b = STEP[d][c]; t1[d + 1] = b and wk[b] and b or false end
                nb[c] = t1
            end
        end
        lv.nb = nb
    end
    local gemOf = {}
    for k, gi in ipairs(lv.gems) do gemOf[gi] = 2 ^ (k - 1) end
    local band = bit.band
    local exit = lv.exit
    do local g = gemOf[pos]; if g and band(mask, g) == 0 then mask = mask + g end end
    if pos == exit and mask == full then return {} end
    local U = noguards and {} or P.unsafeAll(lv)
    local vis, qc, qm, qk = VIS, QC, QM, QK
    -- First a cheap look that ignores which gems you hold: the squares you can ever reach
    -- safely, over (square, time). If a gem you still need or the door is not among them there
    -- is no answer (the full search would come to the same nil). Most generated layouts that
    -- fail, fail here.
    do
        local need, left = {}, 0
        for k, gi in ipairs(lv.gems) do
            if band(mask, 2 ^ (k - 1)) == 0 and not need[gi] then need[gi] = true; left = left + 1 end
        end
        if not need[exit] then need[exit] = true; left = left + 1 end
        STAMP = STAMP + 1
        local st0 = STAMP
        local k0 = t % per
        vis[(pos - 1) * per + k0] = st0
        if need[pos] then need[pos] = nil; left = left - 1 end
        qc[1], qk[1] = pos, k0
        local head, tail = 1, 1
        while head <= tail and left > 0 do
            local c, k = qc[head], qk[head]
            head = head + 1
            local ub = k * 64
            local nk = k + 1
            if nk == per then nk = 0 end
            local nbc = nb[c]
            for d = 1, 5 do
                local b = nbc[d]
                if b and not U[ub + b] then
                    local id = (b - 1) * per + nk
                    if vis[id] ~= st0 then
                        vis[id] = st0
                        if need[b] then need[b] = nil; left = left - 1 end
                        tail = tail + 1
                        qc[tail], qk[tail] = b, nk
                    end
                end
            end
        end
        if left > 0 then return nil end
    end
    local start = ((pos - 1) * NM + mask) * per + t % per
    -- visited marks, links back and queues are kept between searches; a fresh stamp per search
    STAMP = STAMP + 1
    local st, prev, pdir = STAMP, PREV, PDIR
    vis[start] = st
    qc[1], qm[1], qk[1] = pos, mask, t % per
    local head, tail = 1, 1
    -- breadth-first, so depth only grows: the positions at depth L end at index layerEnd
    local depth, layerEnd = 0, 1
    while head <= tail do
        if head > layerEnd then depth, layerEnd = depth + 1, tail end
        if maxlen and depth >= maxlen then return nil end
        local c, m, k = qc[head], qm[head], qk[head]
        head = head + 1
        local cur = ((c - 1) * NM + m) * per + k
        local ub = k * 64
        local nk = k + 1
        if nk == per then nk = 0 end
        local nbc = nb[c]
        for d = 0, 4 do
            local b = nbc[d + 1]
            if b and not U[ub + b] then
                local nm = m
                local g = gemOf[b]
                if g and band(m, g) == 0 then nm = m + g end
                local nid = ((b - 1) * NM + nm) * per + nk
                if vis[nid] ~= st then
                    vis[nid], prev[nid], pdir[nid] = st, cur, d
                    if b == exit and nm == full then
                        local out, x = {}, nid
                        while x ~= start do table.insert(out, 1, pdir[x]); x = prev[x] end
                        return out
                    end
                    tail = tail + 1
                    qc[tail], qm[tail], qk[tail] = b, nm, nk
                end
            end
        end
    end
    return nil
end

-- steps from every square to square `to`, walls in the way, guards ignored
function P.distances(lv, to)
    lv.distc = lv.distc or {}
    if lv.distc[to] then return lv.distc[to] end
    local dd, q, head = { [to] = 0 }, { to }, 1
    lv.distc[to] = dd
    while head <= #q do
        local c = q[head]; head = head + 1
        for d = 1, 4 do
            local b = P.step(c, d)
            if P.walkable(lv, b) and not dd[b] then dd[b] = dd[c] + 1; q[#q + 1] = b end
        end
    end
    return dd
end

-- a greedy thief that plans nothing: it heads for the nearest gem (then the door) by the short
-- way, never takes a step it can see is unsafe, and waits (or sidesteps) when the way is lit.
-- Heists it can clear need no planning; the generator uses it to make the later ones harder.
function P.greedy(lv, limit, pick)
    local s = P.newGame(lv)
    local target, field
    limit = limit or 120
    -- Without pick it is deterministic: once it is back where it was (square, gems, target,
    -- point in the guards' cycle) it goes round the same loop until the limit, so jump to the end.
    local seenAt, trail = (not pick) and {} or nil, {}
    for turn = 1, limit do
        if s.state ~= "play" then break end
        if seenAt then
            local key = ((s.pos * 64 + s.mask) * 64 + (target or 0)) * lv.period + s.t % lv.period
            local was = seenAt[key]
            if was then
                local left = limit - turn + 1
                local L = turn - was
                s.pos = trail[was + left % L]
                s.t, s.moves = s.t + left, s.moves + left
                break
            end
            seenAt[key] = turn
            trail[turn] = s.pos
        end
        if not target or target == s.pos or (P.cell(lv, target) == "E" and P.gemsLeft(lv, s) > 0) then
            target = nil
            local best
            for k, gi in ipairs(lv.gems) do
                if not P.hasGem(lv, s, k) then
                    local dd = P.distances(lv, gi)
                    if dd[s.pos] and (not best or dd[s.pos] < best) then best, target, field = dd[s.pos], gi, dd end
                end
            end
            if not target then target = lv.exit; field = P.distances(lv, lv.exit) end
        end
        local here = field[s.pos] or 99
        local opts = {}
        local U, ub = P.unsafeAll(lv), (s.t % lv.period) * 64
        local bestv, bestd
        for d = 0, 4 do
            local b = d == 0 and s.pos or P.step(s.pos, d)
            if P.walkable(lv, b) and not U[ub + b] then
                local v = (field[b] or 99) - here
                opts[#opts + 1] = { d = d, v = v }
                if not bestv or v < bestv then bestv, bestd = v, d end -- d rises, so ties keep the first
            end
        end
        local choice
        if #opts == 0 then
            for d = 1, 4 do local b = P.step(s.pos, d); if P.walkable(lv, b) and (field[b] or 99) < here then choice = d end end
            choice = choice or 0
        else
            choice = bestd
            if pick and bestv >= 0 then
                table.sort(opts, function(a, b) if a.v ~= b.v then return a.v < b.v end return a.d < b.d end)
                choice = opts[pick(#opts)].d
            end
        end
        P.move(lv, s, choice)
    end
    return s
end

-- ---------------------------------------------------------------- generator
local function connected(cells)
    local first
    for i = 1, P.N do if cells[i] ~= "#" then first = i break end end
    if not first then return false end
    local seen, stack, n = { [first] = true }, { first }, 1
    while #stack > 0 do
        local c = table.remove(stack)
        for d = 1, 4 do
            local b = P.step(c, d)
            if b and cells[b] ~= "#" and not seen[b] then seen[b] = true; n = n + 1; stack[#stack + 1] = b end
        end
    end
    local floor = 0
    for i = 1, P.N do if cells[i] ~= "#" then floor = floor + 1 end end
    return n == floor
end

local function dist(a, b)
    local ax, ay = xy(a)
    local bx, by = xy(b)
    return math.abs(ax - bx) + math.abs(ay - by)
end

-- how hard heist n (1..24) is: guards, gems, lantern reach, the detour the guards must force
function P.difficulty(n)
    n = math.max(1, math.min(n, 30))
    return {
        guards = math.min(4, 1 + math.floor((n + 1) / 6)),
        gems = n <= 2 and 1 or (n <= 6 and 2 or 3),
        range = n <= 3 and 2 or 3,
        walls = 9 + math.floor(n / 4),
        detour = n <= 2 and 1 or (n <= 8 and 2 or (n <= 16 and 3 or 4)),
        maxpar = n <= 3 and 22 or (n <= 8 and 32 or 45),
        -- the greedy thief must clear heists 1-2, must not find the par route from heist 4, must fail from heist 9
        greedy = n >= 9 and "fail" or (n >= 4 and "slow" or (n <= 2 and "win" or nil)),
    }
end

local function makeGuard(r, cells, avoid, used)
    local kind = rnd(r, 10)
    local function free(i) return i and cells[i] ~= "#" and cells[i] ~= "E" and not used[i] and dist(i, avoid) > 2 end
    if kind <= 4 then
        -- loop round a 2x2, 3x2, 2x3 or 3x3 block of squares
        local w, h = rnd(r, 2) + 1, rnd(r, 2) + 1
        local x0, y0 = rnd(r, P.W - w + 1), rnd(r, P.H - h - 1) + 1
        local path = {}
        for x = x0, x0 + w - 1 do path[#path + 1] = idx(x, y0) end
        for y = y0 + 1, y0 + h - 1 do path[#path + 1] = idx(x0 + w - 1, y) end
        for x = x0 + w - 2, x0, -1 do path[#path + 1] = idx(x, y0 + h - 1) end
        for y = y0 + h - 2, y0 + 1, -1 do path[#path + 1] = idx(x0, y) end
        for _, c in ipairs(path) do if not free(c) then return nil end end
        if rnd(r, 2) == 1 then -- the other way round
            local rev = {}
            for k = #path, 1, -1 do rev[#rev + 1] = path[k] end
            path = rev
        end
        return { kind = "loop", path = path }
    elseif kind <= 6 then
        local p = rnd(r, P.N)
        if not free(p) then return nil end
        local d0 = rnd(r, 4)
        local dirs
        if rnd(r, 2) == 1 then dirs = { d0, d0 % 4 + 1, (d0 + 1) % 4 + 1, (d0 + 2) % 4 + 1 } -- turns clockwise
        else dirs = { d0, (d0 + 1) % 4 + 1 } end -- looks one way, then back
        return { kind = "sentry", pos = p, dirs = dirs }
    end
    local p = rnd(r, P.N)
    if not free(p) then return nil end
    local L = rnd(r, 3) + 2 -- 3 to 5 squares
    local path, on = { p }, { [p] = true }
    local d = rnd(r, 4)
    while #path < L do
        if rnd(r, 10) > 7 then d = (d + (rnd(r, 2) == 1 and 0 or 2)) % 4 + 1 end -- turn left or right
        local nx = P.step(path[#path], d)
        if not free(nx) or on[nx] then
            local ok = false
            for _ = 1, 3 do
                d = d % 4 + 1
                nx = P.step(path[#path], d)
                if free(nx) and not on[nx] then ok = true break end
            end
            if not ok then break end
        end
        path[#path + 1] = nx; on[nx] = true
    end
    if #path < 3 then return nil end
    return { kind = "patrol", path = path }
end

local function attempt(r, dif)
    local cells = {}
    for i = 1, P.N do cells[i] = "." end
    -- walls: short segments and single blocks, keeping the top and bottom rows mostly open
    for _ = 1, dif.walls do
        local x, y = rnd(r, P.W), rnd(r, P.H - 2) + 1
        local horiz, len = rnd(r, 2) == 1, rnd(r, 3)
        for k = 0, len - 1 do
            local xx, yy = horiz and x + k or x, horiz and y or y + k
            if xx <= P.W and yy <= P.H - 1 then cells[idx(xx, yy)] = "#" end
        end
    end
    if not connected(cells) then return nil end
    local floor = {}
    for i = 1, P.N do if cells[i] == "." then floor[#floor + 1] = i end end
    -- door on the top row, start on the bottom row
    local tops, bots = {}, {}
    for x = 1, P.W do
        if cells[idx(x, 1)] == "." then tops[#tops + 1] = idx(x, 1) end
        if cells[idx(x, P.H)] == "." then bots[#bots + 1] = idx(x, P.H) end
    end
    if #tops == 0 or #bots == 0 then return nil end
    local exit, start = tops[rnd(r, #tops)], bots[rnd(r, #bots)]
    cells[exit] = "E"
    -- gems in the middle rows, not next to each other
    local gems = {}
    for _ = 1, 40 do
        if #gems == dif.gems then break end
        local c = floor[rnd(r, #floor)]
        local _, y = xy(c)
        local ok = c ~= start and c ~= exit and y > 1 and y < P.H
        for _, g in ipairs(gems) do if dist(g, c) < 3 then ok = false end end
        if ok then gems[#gems + 1] = c end
    end
    if #gems < dif.gems then return nil end
    -- hedges
    for _ = 1, rnd(r, 3) + 1 do
        local c = floor[rnd(r, #floor)]
        local isgem = false
        for _, g in ipairs(gems) do if g == c then isgem = true end end
        if c ~= start and not isgem and cells[c] == "." then cells[c] = "h" end
    end
    -- guards
    local guards, used = {}, {}
    for _ = 1, 60 do
        if #guards == dif.guards then break end
        local g = makeGuard(r, cells, start, used)
        if g then
            guards[#guards + 1] = g
            for _, c in ipairs(g.path or { g.pos }) do used[c] = true end
        end
    end
    if #guards < dif.guards then return nil end
    local per = 1
    for _, g in ipairs(guards) do per = lcm(per, P.period(g)) end
    local lv = { cells = table.concat(cells), start = start, exit = exit, gems = gems, guards = guards,
        range = dif.range, period = per }
    -- the start must be dark and unwatched before your first move
    local l0 = P.lit(lv, 0)
    if l0.lit[start] then return nil end
    -- (the greedy thief is checked last: it costs about as much as the solver, and the solver turns
    -- most layouts down first; the checks don't change anything, so their order doesn't matter)
    local sol = P.solve(lv, nil, nil, nil, nil, dif.maxpar)
    if not sol or #sol > dif.maxpar then return nil end
    local free = P.solve(lv, nil, nil, nil, true)
    lv.par, lv.solution, lv.detour = #sol, sol, #sol - #free
    if lv.detour < dif.detour then return nil end
    if dif.greedy then
        local g = P.greedy(lv)
        if dif.greedy == "win" then
            if g.state ~= "won" then return nil end
        elseif g.state == "won" and (dif.greedy == "fail" or g.moves <= lv.par + 2) then return nil end
    end
    return lv
end

-- a heist from a seed and a difficulty level; always returns a solvable heist
function P.generate(seed, n)
    local dif = P.difficulty(n)
    local r = { v = (seed or 1) % 2147483646 + 1 }
    for _ = 1, 400 do
        local lv = attempt(r, dif)
        if lv then lv.seed, lv.level = seed, n return lv end
    end
    -- very unlucky seed: ask a little less of it
    dif.detour, dif.maxpar = 0, 45
    for _ = 1, 2000 do
        local lv = attempt(r, dif)
        if lv then lv.seed, lv.level = seed, n return lv end
    end
    dif.greedy = nil
    for _ = 1, 4000 do
        local lv = attempt(r, dif)
        if lv then lv.seed, lv.level = seed, n return lv end
    end
    error("no heist for seed " .. tostring(seed))
end

-- campaign heist n (1..24): the same for everyone
function P.heist(n) return P.generate(7919 * n + 104729, n) end

-- the daily heist: the same for everyone on the same date, of middling-to-hard difficulty
function P.daily(ymd)
    local h = 0
    for k = 1, #ymd do h = (h * 31 + ymd:byte(k)) % 2147483647 end
    local d = ymd:match("%-(%d+)$")
    local n = 10 + (tonumber(d or 1) or 1) % 9 -- 10 to 18
    local lv = P.generate(h, n)
    lv.daily = ymd
    return lv
end

return P
