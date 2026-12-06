-- Shakashaka: black squares (some numbered) are fixed. Put black half-square triangles into white squares so that
-- every white area is a rectangle, straight or turned 45°. A number counts the triangles beside it (sideways).
-- Square values: 0 white, 1..4 a triangle whose black right angle is at the top-left, top-right, bottom-right,
-- bottom-left corner. P = { N, black = {[i] = n or -1 (no number)} }
local E = {}
-- corners: 1 TL, 2 TR, 3 BR, 4 BL. For a square seen from one of its corners X, the two 45° slices there:
-- "h" (along the horizontal side) and "v" (along the vertical side). Returns hBlack, vBlack.
local HPAIR = { [1] = 2, [2] = 1, [3] = 4, [4] = 3 } -- corner sharing the horizontal side
local VPAIR = { [1] = 4, [4] = 1, [2] = 3, [3] = 2 } -- corner sharing the vertical side
local function slices(val, isBlack, X)
    if isBlack then return true, true end
    if val == 0 then return false, false end
    if val == X then return true, true end
    if val == HPAIR[X] then return true, false end
    if val == VPAIR[X] then return false, true end
    return false, false -- the opposite corner: all white here
end
E.slices = slices
-- the white runs round a corner of the grid. get(r, c) -> val, isBlack (nil outside: black)
local function vertexOK(get, r, c)
    -- cells round the point between rows r, r+1 and columns c, c+1: NW (r,c) seen from its BR corner (3),
    -- NE (r,c+1) from BL (4), SE (r+1,c+1) from TL (1), SW (r+1,c) from TR (2)
    local s = {}
    local function cell(rr, cc, X)
        local v, b = get(rr, cc)
        if v == nil and not b then return true, true end
        return slices(v, b, X)
    end
    local nwh, nwv = cell(r, c, 3)
    local neh, nev = cell(r, c + 1, 4)
    local seh, sev = cell(r + 1, c + 1, 1)
    local swh, swv = cell(r + 1, c, 2)
    -- clockwise from north: NE v, NE h, SE h, SE v, SW v, SW h, NW h, NW v
    s = { nev, neh, seh, sev, swv, swh, nwh, nwv }
    local white = 0
    for k = 1, 8 do if not s[k] then white = white + 1 end end
    if white == 0 then return true end
    if white == 8 then return true end
    -- find a black slice to start from, then measure each white run
    local start
    for k = 1, 8 do if s[k] then start = k break end end
    local run = 0
    for d = 1, 8 do
        local k = (start + d - 1) % 8 + 1
        if not s[k] then run = run + 1
        else
            if run ~= 0 and run ~= 2 and run ~= 4 then return false end
            run = 0
        end
    end
    if run ~= 0 and run ~= 2 and run ~= 4 then return false end
    return true
end
E.vertexOK = vertexOK

function E.solve(P, limit, budget, rand)
    local N, black = P.N, P.black
    local NN = N * N
    local val = {}
    local function get(r, c)
        if r < 1 or r > N or c < 1 or c > N then return nil, true end
        local i = (r - 1) * N + c
        if black[i] then return nil, true end
        return val[i], false
    end
    -- unknown squares inside the grid: treat as not yet known (vertex checked only when all four are known)
    local function known(r, c)
        if r < 1 or r > N or c < 1 or c > N then return true end
        local i = (r - 1) * N + c
        return black[i] ~= nil or val[i] ~= nil
    end
    local function numOK(i, final)
        local n = black[i]
        if not n or n < 0 then return true end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local t, open = 0, 0
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local p, q = r + d[1], c + d[2]
            if p >= 1 and p <= N and q >= 1 and q <= N then
                local j = (p - 1) * N + q
                if not black[j] then
                    if val[j] == nil then open = open + 1 elseif val[j] > 0 then t = t + 1 end
                end
            end
        end
        if t > n or t + open < n then return false end
        return true
    end
    local count, sol, sol2, steps = 0, nil, nil, 0
    local function checkAround(i)
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        -- the four corners of this square, each checked once all four squares round it are known
        for _, v in ipairs({ { r - 1, c - 1 }, { r - 1, c }, { r, c - 1 }, { r, c } }) do
            local a, b = v[1], v[2]
            if known(a, b) and known(a, b + 1) and known(a + 1, b) and known(a + 1, b + 1) then
                if not vertexOK(get, a, b) then return false end
            end
        end
        -- numbers next to it
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local p, q = r + d[1], c + d[2]
            if p >= 1 and p <= N and q >= 1 and q <= N and black[(p - 1) * N + q] and not numOK((p - 1) * N + q) then return false end
        end
        return true
    end
    local order = { 0, 1, 2, 3, 4 }
    local function rec(i)
        steps = steps + 1
        if budget and steps > budget then return true end
        if i > NN then
            count = count + 1
            local s = {}
            for k = 1, NN do s[k] = black[k] and -1 or val[k] end
            if count == 1 then sol = s else sol2 = s end
            return count >= limit
        end
        if black[i] then
            if not checkAround(i) then return false end
            return rec(i + 1)
        end
        local ord = order
        if rand then
            ord = { 0, 1, 2, 3, 4 }
            for a = 5, 2, -1 do local b = math.random(a) ord[a], ord[b] = ord[b], ord[a] end
        end
        for _, v in ipairs(ord) do
            val[i] = v
            if checkAround(i) then if rec(i + 1) then return true end end
        end
        val[i] = nil
        return false
    end
    rec(1)
    return count, sol, steps, sol2
end

function E.generate(N, budget)
    budget = budget or 300000
    for _ = 1, 100 do
        local black = {}
        local nb = math.floor(N * N * (0.14 + math.random() * 0.08))
        for _ = 1, nb do black[math.random(N * N)] = -1 end
        -- a random filling that obeys the rectangle rule, with plenty of triangles
        local P = { N = N, black = black }
        local n, s = E.solve(P, 1, budget, true)
        if n == 1 and s then
            local tri = 0
            for i = 1, N * N do if s[i] and s[i] > 0 then tri = tri + 1 end end
            if tri >= N then
                for i in pairs(black) do
                    local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                    local t = 0
                    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                        local p, q = r + d[1], c + d[2]
                        if p >= 1 and p <= N and q >= 1 and q <= N and s[(p - 1) * N + q] > 0 then t = t + 1 end
                    end
                    black[i] = t
                end
                local m, s1, st = E.solve(P, 2, budget)
                if st <= budget and m == 1 then
                    local list = {}
                    for i in pairs(black) do list[#list + 1] = i end
                    for a = #list, 2, -1 do local b = math.random(a) list[a], list[b] = list[b], list[a] end
                    for _, i in ipairs(list) do
                        local x = black[i]
                        black[i] = -1
                        local m2, _, st2 = E.solve(P, 2, budget)
                        if st2 > budget or m2 ~= 1 then black[i] = x end
                    end
                    P.sol = s1
                    return P
                end
            end
        end
    end
end
return E
