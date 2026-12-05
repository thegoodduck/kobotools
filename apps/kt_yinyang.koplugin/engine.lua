-- Yin-Yang: every cell black (1) or white (2); each colour one orthogonally connected group; no 2×2 of one colour.
local E = {}
local function idx(N, r, c) return (r - 1) * N + c end

-- is colour v (with unknowns 0 allowed as bridges) still one group covering all its cells?
local function connected(N, g, v)
    local start
    for i = 1, N * N do if g[i] == v then start = i break end end
    if not start then return true end
    local seen, stack, n = { [start] = true }, { start }, 0
    while #stack > 0 do
        local i = table.remove(stack)
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local nb = { r > 1 and i - N, r < N and i + N, c > 1 and i - 1, c < N and i + 1 }
        for k = 1, 4 do
            local j = nb[k]
            if j and not seen[j] and (g[j] == v or g[j] == 0) then seen[j] = true; stack[#stack + 1] = j end
        end
    end
    for i = 1, N * N do if g[i] == v and not seen[i] then return false end end
    return true
end
E.connected = connected

-- the 2×2 blocks containing cell i: bad when all four are one colour, or a checkerboard
local function blockBad(N, g, i)
    local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
    for dr = -1, 0 do for dc = -1, 0 do
        local r0, c0 = r + dr, c + dc
        if r0 >= 1 and c0 >= 1 and r0 < N and c0 < N then
            local a, b, x, d = g[idx(N, r0, c0)], g[idx(N, r0, c0 + 1)], g[idx(N, r0 + 1, c0)], g[idx(N, r0 + 1, c0 + 1)]
            if a ~= 0 and b ~= 0 and x ~= 0 and d ~= 0 then
                if a == b and b == x and x == d then return true end
                if a == d and b == x and a ~= b then return true end
            end
        end
    end end
    return false
end
E.blockBad = blockBad

-- count solutions (up to limit) given clues giv[i] in {0,1,2}; returns count, a solution, ok (false if node cap hit)
function E.solve(N, giv, limit, maxNodes)
    limit = limit or 2
    maxNodes = maxNodes or 200000
    local g = {}
    for i = 1, N * N do g[i] = giv[i] or 0 end
    for i = 1, N * N do if g[i] ~= 0 and blockBad(N, g, i) then return 0 end end
    if not connected(N, g, 1) or not connected(N, g, 2) then return 0 end
    local count, sol, nodes, aborted = 0, nil, 0, false
    local function rec(i)
        if count >= limit or aborted then return end
        while i <= N * N and g[i] ~= 0 do i = i + 1 end
        if i > N * N then
            count = count + 1
            if not sol then sol = {} for k = 1, N * N do sol[k] = g[k] end end
            return
        end
        nodes = nodes + 1
        if nodes > maxNodes then aborted = true return end
        for v = 1, 2 do
            g[i] = v
            if not blockBad(N, g, i) and connected(N, g, 1) and connected(N, g, 2) then rec(i + 1) end
            g[i] = 0
            if count >= limit or aborted then break end
        end
    end
    rec(1)
    return count, sol, not aborted
end

-- a random valid filling: grow black from one cell while white stays connected
local function randomSolution(N)
    for _ = 1, 400 do
        local g = {}
        for i = 1, N * N do g[i] = 2 end
        local s = math.random(N * N)
        g[s] = 1
        local blacks = 1
        local target = math.floor(N * N * (0.4 + math.random() * 0.15))
        local stuck = 0
        while stuck < 400 do
            -- candidates: white cells next to black
            local cand = {}
            for i = 1, N * N do
                if g[i] == 2 then
                    local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                    if (r > 1 and g[i - N] == 1) or (r < N and g[i + N] == 1) or (c > 1 and g[i - 1] == 1) or (c < N and g[i + 1] == 1) then cand[#cand + 1] = i end
                end
            end
            if #cand == 0 then break end
            local i = cand[math.random(#cand)]
            g[i] = 1
            local ok = not blockBad(N, g, i) and connected(N, g, 2)
            if ok then
                -- a white cell can't be left with no white neighbour... connected() covers it
                blacks = blacks + 1
            else
                g[i] = 2; stuck = stuck + 1
            end
            -- stop once the white side has no 2×2 left and we are near the target
            if blacks >= target then
                local bad = false
                for k = 1, N * N do if g[k] == 2 and blockBad(N, g, k) then bad = true break end end
                if not bad then return g end
            end
        end
        local bad = false
        for k = 1, N * N do if blockBad(N, g, k) then bad = true break end end
        if not bad and connected(N, g, 1) and connected(N, g, 2) and blacks >= N * N * 0.3 then return g end
    end
end
E.randomSolution = randomSolution

-- a puzzle with a unique solution: clues removed one at a time while the answer stays unique
function E.generate(N, maxNodes)
    while true do
        local sol = randomSolution(N)
        if sol then
            local giv = {}
            for i = 1, N * N do giv[i] = sol[i] end
            local order = {}
            for i = 1, N * N do order[i] = i end
            for i = #order, 2, -1 do local j = math.random(i) order[i], order[j] = order[j], order[i] end
            for _, i in ipairs(order) do
                local keep = giv[i]
                giv[i] = 0
                local n, _, ok = E.solve(N, giv, 2, maxNodes or 3000)
                if n ~= 1 or not ok then giv[i] = keep end
            end
            return giv, sol
        end
    end
end
return E
