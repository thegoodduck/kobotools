-- Creek: shade squares (1 = shaded, 2 = white). A number on a grid corner = shaded squares among the (up to 4) touching it.
-- All white squares form one connected group.
local E = {}
-- corners are numbered k = i * (N + 1) + j + 1 for i, j in 0..N; cell i is (r, c) with index (r - 1) * N + c
function E.cornerCells(N, k)
    local i, j = math.floor((k - 1) / (N + 1)), (k - 1) % (N + 1)
    local out = {}
    for r = i, i + 1 do for c = j, j + 1 do
        if r >= 1 and r <= N and c >= 1 and c <= N then out[#out + 1] = (r - 1) * N + c end
    end end
    return out
end
function E.cellCorners(N, x)
    local r, c = math.floor((x - 1) / N) + 1, (x - 1) % N + 1
    local out = {}
    for i = r - 1, r do for j = c - 1, c do out[#out + 1] = i * (N + 1) + j + 1 end end
    return out
end
local function whiteConnected(N, g)
    local start
    for i = 1, N * N do if g[i] ~= 1 then start = i break end end
    if not start then return true end
    local seen, stack = { [start] = true }, { start }
    while #stack > 0 do
        local i = table.remove(stack)
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local nb = { r > 1 and i - N, r < N and i + N, c > 1 and i - 1, c < N and i + 1 }
        for k = 1, 4 do
            local j = nb[k]
            if j and not seen[j] and g[j] ~= 1 then seen[j] = true; stack[#stack + 1] = j end
        end
    end
    for i = 1, N * N do if g[i] == 2 and not seen[i] then return false end end
    return true
end
E.whiteConnected = whiteConnected

-- clue[k] = number or nil. Count solutions up to limit.
function E.solve(N, clue, limit, maxNodes)
    limit = limit or 2
    maxNodes = maxNodes or 200000
    local g = {}
    for i = 1, N * N do g[i] = 0 end
    local CC, XC = {}, {}
    for k = 1, (N + 1) * (N + 1) do CC[k] = E.cornerCells(N, k) end
    for x = 1, N * N do XC[x] = E.cellCorners(N, x) end
    local function okAt(x)
        for _, k in ipairs(XC[x]) do
            local v = clue[k]
            if v then
                local sh, un = 0, 0
                for _, y in ipairs(CC[k]) do if g[y] == 1 then sh = sh + 1 elseif g[y] == 0 then un = un + 1 end end
                if sh > v or sh + un < v then return false end
            end
        end
        return true
    end
    local count, sol, nodes, aborted = 0, nil, 0, false
    local function rec(x)
        if count >= limit or aborted then return end
        if x > N * N then
            count = count + 1
            if not sol then sol = {} for k = 1, N * N do sol[k] = g[k] end end
            return
        end
        nodes = nodes + 1
        if nodes > maxNodes then aborted = true return end
        for v = 1, 2 do
            g[x] = v
            if okAt(x) and whiteConnected(N, g) then rec(x + 1) end
            g[x] = 0
            if count >= limit or aborted then break end
        end
    end
    rec(1)
    return count, sol, not aborted
end

function E.randomSolution(N, frac)
    local g = {}
    for i = 1, N * N do g[i] = 2 end
    local order = {}
    for i = 1, N * N do order[i] = i end
    for i = #order, 2, -1 do local j = math.random(i) order[i], order[j] = order[j], order[i] end
    local target, n = math.floor(N * N * frac), 0
    for _, i in ipairs(order) do
        if n >= target then break end
        g[i] = 1
        if whiteConnected(N, g) then n = n + 1 else g[i] = 2 end
    end
    return g
end

function E.generate(N, maxNodes)
    local sol = E.randomSolution(N, 0.38 + math.random() * 0.1)
    local clue = {}
    local K = (N + 1) * (N + 1)
    for k = 1, K do
        local s = 0
        for _, y in ipairs(E.cornerCells(N, k)) do if sol[y] == 1 then s = s + 1 end end
        clue[k] = s
    end
    local order = {}
    for k = 1, K do order[k] = k end
    for i = #order, 2, -1 do local j = math.random(i) order[i], order[j] = order[j], order[i] end
    for _, k in ipairs(order) do
        local keep = clue[k]
        clue[k] = nil
        local n, _, ok = E.solve(N, clue, 2, maxNodes or 4000)
        if n ~= 1 or not ok then clue[k] = keep end
    end
    -- the answer, as the unique solution of the final clues
    local _, s = E.solve(N, clue, 1, 10 ^ 7)
    return clue, s or sol
end
return E
