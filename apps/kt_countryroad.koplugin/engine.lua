-- Country Road: one loop through square centres. It enters every region exactly once; a region's number is
-- how many of its squares the loop uses; two unused squares in different regions may not touch side by side.
-- P = { N, reg = {[i] = region id}, nreg, num = {[region] = n or nil} }
local E = {}
local DR = { -1, 0, 1, 0 }
local DC = { 0, 1, 0, -1 }
function E.solve(P, limit, budget)
    local N, reg, num = P.N, P.reg, P.num
    local NN = N * N
    local h, v, on = {}, {}, {}
    local parent = {}
    for i = 1, NN do parent[i] = i end
    local trail = {}
    local function find(x) while parent[x] ~= x do x = parent[x] end return x end
    local function union(a, b)
        a, b = find(a), find(b)
        if a == b then return false end
        parent[a] = b; trail[#trail + 1] = a
        return true
    end
    local function undoTo(n) while #trail > n do local a = table.remove(trail) parent[a] = a end end
    local size, cnt, left, cross = {}, {}, {}, {}
    for k = 1, P.nreg do size[k], cnt[k], cross[k] = 0, 0, 0 end
    for i = 1, NN do size[reg[i]] = size[reg[i]] + 1 end
    for k = 1, P.nreg do left[k] = size[k] end
    -- after this many squares of a region are decided, how many are still to come
    local count, sol, sol2, steps = 0, nil, nil, 0
    local closed = false
    local function snapshot()
        local s = { on = {}, h = {}, v = {} }
        for i = 1, NN do s.on[i] = on[i] and 1 or 0; s.h[i] = h[i] or 0; s.v[i] = v[i] or 0 end
        return s
    end
    local function okRegion(k)
        if num[k] and (cnt[k] > num[k] or cnt[k] + left[k] < num[k]) then return false end
        if cross[k] > 2 then return false end
        -- finished region: it must have been entered (and left) exactly once
        if left[k] == 0 and cross[k] ~= 2 and P.nreg > 1 then return false end
        return true
    end
    local function rec(i)
        steps = steps + 1
        if budget and steps > budget then return true end
        if i > NN then
            if not closed then return false end
            count = count + 1
            if count == 1 then sol = snapshot() else sol2 = snapshot() end
            return count >= limit
        end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local up = r > 1 and v[i - N] or 0
        local left0 = c > 1 and h[i - 1] or 0
        local k = reg[i]
        left[k] = left[k] - 1
        -- unused square
        if up == 0 and left0 == 0 then
            local ok = true
            if c > 1 and not on[i - 1] and reg[i - 1] ~= k then ok = false end
            if r > 1 and not on[i - N] and reg[i - N] ~= k then ok = false end
            if ok and okRegion(k) then
                h[i], v[i] = 0, 0
                if rec(i + 1) then return true end
                h[i], v[i] = nil, nil
            end
        end
        if not closed then
            on[i] = true
            cnt[k] = cnt[k] + 1
            for right = 0, (c < N) and 1 or 0 do
                for down = 0, (r < N) and 1 or 0 do
                    if up + left0 + right + down == 2 then
                        local mark = #trail
                        local ok, closes = true, false
                        if up == 1 and not union(i, i - N) then closes = true end
                        if left0 == 1 and not union(i, i - 1) then if closes then ok = false else closes = true end end
                        -- border crossings
                        local ck = {}
                        local function crossTo(j) if reg[j] ~= k then cross[k] = cross[k] + 1; cross[reg[j]] = cross[reg[j]] + 1; ck[#ck + 1] = j end end
                        if right == 1 then crossTo(i + 1) end
                        if down == 1 then crossTo(i + N) end
                        if ok and closes then
                            if right == 1 or down == 1 then ok = false end
                            if ok then
                                local root = find(i)
                                for j = 1, i do if on[j] and find(j) ~= root then ok = false break end end
                                for j = math.max(1, i - N + 1), i - 1 do if v[j] == 1 then ok = false break end end
                            end
                        end
                        if ok then
                            for _, j in ipairs(ck) do if not okRegion(reg[j]) then ok = false end end
                            if not okRegion(k) then ok = false end
                        end
                        if ok then
                            h[i], v[i] = right, down
                            if closes then closed = true end
                            if rec(i + 1) then return true end
                            if closes then closed = false end
                            h[i], v[i] = nil, nil
                        end
                        for _, j in ipairs(ck) do cross[k] = cross[k] - 1; cross[reg[j]] = cross[reg[j]] - 1 end
                        undoTo(mark)
                    end
                end
            end
            cnt[k] = cnt[k] - 1
            on[i] = nil
        end
        left[k] = left[k] + 1
        return false
    end
    rec(1)
    return count, sol, steps, sol2
end

-- regions from a loop: cut the loop into runs, each run seeds a region; unused squares join a neighbouring region
function E.regionsFor(N, h, v, on)
    local NN = N * N
    -- walk the loop in order
    local order = {}
    local start
    for i = 1, NN do if on[i] then start = i break end end
    local prev, cur = nil, start
    repeat
        order[#order + 1] = cur
        local r, c = math.floor((cur - 1) / N) + 1, (cur - 1) % N + 1
        local nxt
        local cands = {}
        if c < N and h[cur] == 1 then cands[#cands + 1] = cur + 1 end
        if c > 1 and h[cur - 1] == 1 then cands[#cands + 1] = cur - 1 end
        if r < N and v[cur] == 1 then cands[#cands + 1] = cur + N end
        if r > 1 and v[cur - N] == 1 then cands[#cands + 1] = cur - N end
        for _, j in ipairs(cands) do if j ~= prev then nxt = j break end end
        prev, cur = cur, nxt
    until cur == start or not cur
    local reg = {}
    local n = 0
    local k = 1
    local L = #order
    local off = math.random(L) - 1
    while k <= L do
        local run = math.random(1, 4)
        n = n + 1
        for j = k, math.min(L, k + run - 1) do reg[order[(j - 1 + off) % L + 1]] = n end
        k = k + run
    end
    -- unused squares: whole connected patches join one neighbouring region
    local seen = {}
    for i = 1, NN do
        if not on[i] and not seen[i] then
            local comp, stack = {}, { i }
            seen[i] = true
            local nbr = {}
            while #stack > 0 do
                local x = table.remove(stack)
                comp[#comp + 1] = x
                local r, c = math.floor((x - 1) / N) + 1, (x - 1) % N + 1
                for d = 1, 4 do
                    local p, q = r + DR[d], c + DC[d]
                    if p >= 1 and p <= N and q >= 1 and q <= N then
                        local j = (p - 1) * N + q
                        if on[j] then nbr[#nbr + 1] = reg[j]
                        elseif not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                    end
                end
            end
            local g = nbr[math.random(#nbr)]
            for _, x in ipairs(comp) do reg[x] = g end
        end
    end
    return reg, n
end

function E.generate(N, randomLoop, budget)
    budget = budget or 300000
    for _ = 1, 60 do
        local h, v, on = randomLoop(N)
        local reg, nreg = E.regionsFor(N, h, v, on)
        local P = { N = N, reg = reg, nreg = nreg, num = {} }
        for i = 1, N * N do if on[i] then P.num[reg[i]] = (P.num[reg[i]] or 0) + 1 end end
        local n, s1, steps = E.solve(P, 2, budget)
        if steps <= budget and n == 1 then
            -- drop numbers while the answer stays unique
            local ks = {}
            for k = 1, nreg do ks[k] = k end
            for a = #ks, 2, -1 do local b = math.random(a) ks[a], ks[b] = ks[b], ks[a] end
            for _, k in ipairs(ks) do
                local x = P.num[k]
                P.num[k] = nil
                local m, _, st2 = E.solve(P, 2, budget)
                if st2 > budget or m ~= 1 then P.num[k] = x end
            end
            P.on, P.h, P.v = s1.on, s1.h, s1.v
            return P
        end
    end
end
return E
