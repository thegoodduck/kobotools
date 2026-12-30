-- Numbers Round: Reach the target from six numbers with + − × ÷, TV-quiz style. Easy to hard
-- ENGINE START
-- Declare's "best possible" answer. The original was a plain depth-first search that kept the
-- first strictly-closer value it met (up to ~7 s on a PC when the target can't be reached). The
-- result is the same here, found faster in two steps:
-- 1. bestDistance: how close any expression can get, from the values each subset of the numbers
--    can make (no expressions, just numbers).
-- 2. solveBest: the same depth-first walk in the same order, stopping at the first value that
--    close. That is exactly what the original kept: the best only ever changed to a strictly
--    closer value, so it ended on the first one at the best distance. Each multiset of numbers is
--    walked once (a second visit only meets values already seen), and expression text is built
--    only for the answer.
local band, rshift, abs = bit.band, bit.rshift, math.abs
-- closest distance to target over every value the numbers can make
-- (stop: give up early once a value this close turns up, 0 when left out; n: use vals[1..n])
local function bestDistance(vals, target, stop, n)
    stop = stop or 0
    n = n or #vals
    local full = bit.lshift(1, n) - 1
    local V, near = {}, {}
    local best = math.huge
    for i = 1, n do
        local m = bit.lshift(1, i - 1)
        V[m] = { vals[i] }; near[m] = abs(vals[i] - target)
        if near[m] < best then best = near[m] end
    end
    -- masks in order of size so parts are done first
    local bysize = {}
    for m = 1, full do
        local c, x = 0, m while x > 0 do c = c + band(x, 1); x = rshift(x, 1) end
        bysize[c] = bysize[c] or {}; table.insert(bysize[c], m)
    end
    for size = 2, n do
        for _, m in ipairs(bysize[size]) do
            if best <= stop then return best end
            local last = m == full
            local set, arr = {}, {}
            local nb = last and best or math.huge
            local low = band(m, -m)
            local s = band(m - 1, m)
            -- (for all six numbers only the distance matters, so stop at an exact hit)
            while s > 0 and nb > stop do
                if band(s, low) ~= 0 then
                    local A, B = V[s], V[m - s]
                    for ia = 1, #A do local a = A[ia]
                        if nb <= stop then break end
                        for ib = 1, #B do local b = B[ib]
                            local r1, r2 = a + b, a * b
                            local r3 = a > b and a - b or b - a
                            local r4
                            if a >= b then if a % b == 0 then r4 = a / b end elseif b % a == 0 then r4 = b / a end
                            if last then
                                local d = abs(r1 - target) if d < nb then nb = d end
                                d = abs(r2 - target) if d < nb then nb = d end
                                if r3 > 0 then d = abs(r3 - target) if d < nb then nb = d end end
                                if r4 then d = abs(r4 - target) if d < nb then nb = d end end
                            else
                                if not set[r1] then set[r1] = true; arr[#arr + 1] = r1 end
                                if not set[r2] then set[r2] = true; arr[#arr + 1] = r2 end
                                if r3 > 0 and not set[r3] then set[r3] = true; arr[#arr + 1] = r3 end
                                if r4 and not set[r4] then set[r4] = true; arr[#arr + 1] = r4 end
                            end
                        end
                    end
                end
                s = band(s - 1, m)
            end
            if last then near[m] = nb
            else
                V[m] = arr
                local mn = math.huge
                for k = 1, #arr do local d = abs(arr[k] - target) if d < mn then mn = d end end
                near[m] = mn
            end
            if near[m] < best then best = near[m] end
        end
    end
    return best
end

-- Expression text. The original wrote a÷b×c and a÷b÷c for a÷(b×c) and a÷(b÷c), which read as
-- a different number (e.g. "8×(50+(25+100)÷75÷3)" for 440); a divisor that is itself a × or ÷
-- now gets brackets. old = true writes it the original way (the tests compare with that).
local function exprText(n, old)
    if not n.op then return n.s end
    local a, b = exprText(n.a, old), exprText(n.b, old)
    if n.op == 1 then return "(" .. a .. "+" .. b .. ")"
    elseif n.op == 2 then return a .. "×" .. b
    elseif n.op == 3 then return "(" .. a .. "−" .. b .. ")" end
    if not old and (n.b.op == 2 or n.b.op == 4) then b = "(" .. b .. ")" end
    return a .. "÷" .. b
end
-- list: { {v=, e=}, ... } (e = the number as text); returns bestv, beste (beste as text; old: as
-- the original wrote it).
local PRECHECK = 4
local function solveBest(list, target, old)
    local vals = {}
    for k, it in ipairs(list) do vals[k] = it.v end
    local goal = bestDistance(vals, target)
    local found
    -- multisets already walked, as a trie keyed by their values in increasing order
    local seen = {}
    local kv = {}
    local function rec(l, n)
        for k = 1, n do
            if abs(l[k].v - target) == goal then found = l[k]; return true end
        end
        if n < 2 then return false end
        local rest = {}
        for i = 1, n do for j = 1, n do if i ~= j then
            local a, b = l[i], l[j]
            local m = 0
            for k = 1, n do if k ~= i and k ~= j then m = m + 1; rest[m] = l[k] end end
            local av, bv = a.v, b.v
            -- candidates in the original order: +, ×, − (a > b), ÷ (b divides a)
            for c = 1, 4 do
                local v, mixed
                if c == 1 then v = av + bv; mixed = a.x or b.x
                elseif c == 2 then v = av * bv; mixed = true
                elseif c == 3 then if av > bv then v = av - bv; mixed = true end
                elseif bv > 0 and av % bv == 0 then v = av / bv; mixed = true end
                -- the original skipped i > j unless the expression text had −, × or ÷ in it
                if v and (i < j or mixed) then
                    if m == 0 then
                        -- the last number: no need to remember it, just see if it is the answer
                        if abs(v - target) == goal then
                            found = { v = v, op = c, a = a, b = b }
                            return true
                        end
                    else
                        -- sorted values of the new position (insertion sort, at most 6)
                        for k = 1, m do
                            local x = rest[k].v
                            local p = k
                            while p > 1 and kv[p - 1] > x do kv[p] = kv[p - 1]; p = p - 1 end
                            kv[p] = x
                        end
                        local p = m + 1
                        while p > 1 and kv[p - 1] > v do kv[p] = kv[p - 1]; p = p - 1 end
                        kv[p] = v
                        local node, fresh = seen, false
                        for k = 1, m + 1 do
                            local x = kv[k]
                            local nx = node[x]
                            if not nx then nx = {}; node[x] = nx; fresh = true end
                            node = nx
                        end
                        -- a full trie path can also end inside a longer multiset's path
                        if not node[0] then node[0] = true; fresh = true end
                        if fresh then
                            rest[m + 1] = { v = v, op = c, a = a, b = b, x = mixed }
                            -- a big position is first checked cheaply (values only) for any
                            -- best-distance value at all; most early ones have none
                            if m + 1 < PRECHECK or bestDistance(kv, target, goal, m + 1) == goal then
                                if rec(rest, m + 1) then return true end
                            end
                        end
                    end
                end
            end
        end end end
        return false
    end
    local l = {}
    for k, it in ipairs(list) do l[k] = { v = it.v, s = it.e, x = it.e:find("[−×÷]") ~= nil } end
    rec(l, #l)
    if not found then return nil, nil end
    return found.v, exprText(found, old)
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("numbersround")
    local best = st:readSetting("best", 0)
    local large = st:readSetting("large", 1)
    local nums, target, avail, pick, op, hist, G
    local function newRound()
        local LARGE = K.shuffle({ 25, 50, 75, 100 })
        local small = {}
        for i = 1, 10 do small[#small + 1] = i; small[#small + 1] = i end
        K.shuffle(small)
        nums = {}
        for i = 1, large do nums[#nums + 1] = LARGE[i] end
        for i = 1, 6 - large do nums[#nums + 1] = small[i] end
        target = math.random(101, 999)
        avail = {} for i = 1, 6 do avail[i] = { v = nums[i] } end
        pick, op, hist = nil, nil, {}
    end
    local function closest() local b for _, a in ipairs(avail) do if a and (not b or math.abs(a.v - target) < math.abs(b - target)) then b = a.v end end return b end
    local function score() local d = math.abs((closest() or 0) - target); return d == 0 and 10 or (d <= 5 and 7 or (d <= 10 and 5 or 0)) end
    local function status() G.set(string.format("Target %d   closest %d   worth %d pts   (best %d)", target, closest() or 0, score(), best)) end
    local function paint(bb, x, y, w, h)
        K.rbox(bb, x + w / 2 - 220, y + 10, 440, 150, K.C.navy, K.BLACK, 3, 20)
        K.drawText(bb, tostring(target), 110, x + w / 2 - 220, y + 10, 440, 150, K.C.yellow, true)
        local cw = math.floor(w / 3) - 20
        for i = 1, 6 do
            local a = avail[i]
            local cx, cy = x + ((i - 1) % 3) * (cw + 30), y + 200 + math.floor((i - 1) / 3) * 190
            if a then
                K.rbox(bb, cx, cy, cw, 170, pick == i and K.C.lyellow or K.C.lblue, pick == i and K.C.orange or K.C.blue, pick == i and 7 or 3, 20)
                K.drawText(bb, tostring(a.v), 70, cx, cy, cw, 170, K.BLACK, true)
            end
        end
        local ops = { "+", "−", "×", "÷" }
        local ow = math.floor(w / 4)
        for i, o in ipairs(ops) do
            K.rbox(bb, x + (i - 1) * ow + 10, y + h - 190, ow - 20, 170, op == i and K.C.blue or K.WHITE, K.C.blue, 4, 20)
            K.drawText(bb, o, 90, x + (i - 1) * ow + 10, y + h - 190, ow - 20, 170, op == i and K.WHITE or K.C.blue, true)
        end
    end
    local function tap(tx, ty)
        if ty > G.bh - 200 then if pick then op = math.floor(tx / (G.bw / 4)) + 1; G.redraw() end return end
        local cw = math.floor(G.bw / 3) - 20
        if ty < 200 then return end
        local i = math.floor((ty - 200) / 190) * 3 + math.floor(tx / (cw + 30)) + 1
        if not avail[i] then return end
        if pick and op and i ~= pick then
            local a, b = avail[pick].v, avail[i].v
            local v
            if op == 1 then v = a + b elseif op == 2 then v = a - b elseif op == 3 then v = a * b elseif b ~= 0 and a % b == 0 then v = a / b end
            if not v or v <= 0 then G.set("Only positive whole numbers allowed"); return end
            hist[#hist + 1] = K.copy(avail)
            avail[i] = { v = v }; avail[pick] = false
            pick, op = nil, nil
        else pick, op = i, nil end
        status(); G.redraw()
    end
    newRound()
    G = K.game{ title = "Numbers Round", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Declare", bg = K.C.lgreen, callback = function()
            local s = score()
            local bv, be = solveBest((function() local l = {} for i = 1, 6 do l[i] = { v = nums[i], e = tostring(nums[i]) } end return l end)(), target)
            if s > best then best = s; st:saveSetting("best", best); st:flush() end
            K.info(string.format("You got %d → %d points.\n\nBest possible: %d\n%s", closest() or 0, s, bv or 0, be or ""), 10)
            newRound(); status(); G.redraw(true) end },
          { text = "Undo", callback = function() local hh = table.remove(hist); if hh then avail = hh end pick, op = nil, nil; status(); G.redraw() end },
          { text = "Large: " .. large, callback = function() large = large % 4 + 1; st:saveSetting("large", large); st:flush(); G.buttons[1][3]:setText("Large: " .. large, G.buttons[1][3].width); newRound(); status(); G.redraw(true) end },
          { text = "New", callback = function() newRound(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
