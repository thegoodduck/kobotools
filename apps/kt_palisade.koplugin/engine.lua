-- Palisade engine. Split an N×N grid into regions of K squares each. A clue on a square = how many of its
-- four sides are walls (a region border or the edge of the board).
local E = {}

local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
end

local function nbs(N, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    return r > 0 and i - N or nil, r < N - 1 and i + N or nil, c > 0 and i - 1 or nil, c < N - 1 and i + 1 or nil
end
E.nbs = nbs

-- every fixed polyomino of K squares, as offsets {dr, dc} from its first square (top row, leftmost)
local SHAPES = {}
local function polyominoes(K)
    if SHAPES[K] then return SHAPES[K] end
    local function norm(cells)
        table.sort(cells, function(x, y) return x[1] < y[1] or (x[1] == y[1] and x[2] < y[2]) end)
        local r0, c0 = cells[1][1], cells[1][2]
        local out, key = {}, {}
        for k, p in ipairs(cells) do out[k] = { p[1] - r0, p[2] - c0 }; key[k] = (p[1] - r0) .. ":" .. (p[2] - c0) end
        return out, table.concat(key, ",")
    end
    local level = { { { 0, 0 } } }
    for _ = 2, K do
        local nxt, seen = {}, {}
        for _, sh in ipairs(level) do
            local has = {}
            for _, p in ipairs(sh) do has[p[1] * 64 + p[2]] = true end
            for _, p in ipairs(sh) do
                for _, d in ipairs{ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
                    local q = { p[1] + d[1], p[2] + d[2] }
                    if not has[q[1] * 64 + q[2]] then
                        local cells = {}
                        for k, x in ipairs(sh) do cells[k] = { x[1], x[2] } end
                        cells[#cells + 1] = q
                        local n, key = norm(cells)
                        if not seen[key] then seen[key] = true; nxt[#nxt + 1] = n end
                    end
                end
            end
        end
        level = nxt
    end
    SHAPES[K] = level
    return level
end
E.polyominoes = polyominoes

-- the ways to cover square a (the first empty one) with a region of K empty squares
local function shapesAt(N, K, reg, a)
    local r0, c0 = math.floor((a - 1) / N), (a - 1) % N
    local out = {}
    for _, sh in ipairs(polyominoes(K)) do
        local cells, ok = {}, true
        for k, p in ipairs(sh) do
            local r, c = r0 + p[1], c0 + p[2]
            if r < 0 or r >= N or c < 0 or c >= N then ok = false break end
            local i = r * N + c + 1
            if reg[i] ~= 0 then ok = false break end
            cells[k] = i
        end
        if ok then out[#out + 1] = cells end
    end
    return out
end

-- every empty patch must hold a multiple of K squares
local function patchesOK(N, K, reg)
    local seen = {}
    for i = 1, N * N do
        if reg[i] == 0 and not seen[i] then
            local n, stack = 0, { i }
            seen[i] = true
            while #stack > 0 do
                local v = table.remove(stack); n = n + 1
                local u, d, l, r = nbs(N, v)
                for _, j in ipairs{ u or 0, d or 0, l or 0, r or 0 } do
                    if j > 0 and reg[j] == 0 and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                end
            end
            if n % K ~= 0 then return false end
        end
    end
    return true
end

-- walls around square i so far: known count and unknown sides
local function wallsAt(N, reg, i)
    local known, unknown = 0, 0
    local u, d, l, r = nbs(N, i)
    for _, j in ipairs{ u or -1, d or -1, l or -1, r or -1 } do
        if j == -1 then known = known + 1
        elseif reg[i] == 0 or reg[j] == 0 then unknown = unknown + 1
        elseif reg[j] ~= reg[i] then known = known + 1 end
    end
    return known, unknown
end
E.wallsAt = wallsAt

-- count partitions matching the clues (cell → 0..4), up to limit; also returns the first
function E.solve(N, K, clue, limit, rand, budget)
    limit = limit or 2
    local reg = {}
    for i = 1, N * N do reg[i] = 0 end
    local count, first, steps, nreg = 0, nil, 0, 0
    local function clueOK(cells)
        -- clues on and next to the new region
        local check = {}
        for _, i in ipairs(cells) do
            check[i] = true
            local u, d, l, r = nbs(N, i)
            for _, j in ipairs{ u or 0, d or 0, l or 0, r or 0 } do if j > 0 then check[j] = true end end
        end
        for i in pairs(check) do
            local k = clue[i]
            if k then
                local known, unknown = wallsAt(N, reg, i)
                if known > k or known + unknown < k then return false end
            end
        end
        return true
    end
    local function rec()
        if count >= limit then return end
        steps = steps + 1
        if budget and steps > budget then count = limit return end
        local a
        for i = 1, N * N do if reg[i] == 0 then a = i break end end
        if not a then
            count = count + 1
            if not first then first = {} for i = 1, N * N do first[i] = reg[i] end end
            return
        end
        local shapes = shapesAt(N, K, reg, a)
        if rand then shuffle(shapes) end
        nreg = nreg + 1
        for _, s in ipairs(shapes) do
            for _, i in ipairs(s) do reg[i] = nreg end
            if clueOK(s) and patchesOK(N, K, reg) then rec() end
            for _, i in ipairs(s) do reg[i] = 0 end
            if count >= limit then break end
        end
        nreg = nreg - 1
    end
    rec()
    return count, first
end

function E.clueOf(N, reg, i) return (wallsAt(N, reg, i)) end

local BUDGET = 2500
function E.generate(N, K, keep)
    for _ = 1, 40 do
        local c, reg = E.solve(N, K, {}, 1, true, BUDGET)
        if c == 1 and reg then
            local clue = {}
            for i = 1, N * N do clue[i] = E.clueOf(N, reg, i) end
            if E.solve(N, K, clue, 2, false, BUDGET) == 1 then
                local order = {}
                for i = 1, N * N do order[i] = i end
                shuffle(order)
                local left = N * N
                for _, i in ipairs(order) do
                    if left <= (keep or 0) then break end
                    local v = clue[i]
                    clue[i] = nil
                    if E.solve(N, K, clue, 2, false, BUDGET) ~= 1 then clue[i] = v else left = left - 1 end
                end
                return clue, reg
            end
        end
    end
end

return E
