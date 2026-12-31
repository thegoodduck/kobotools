-- Train Tracks: one track from the entrance (left edge, row A) to the exit (bottom edge, column B).
-- Edges: h[(r-1)*N+c] joins (r,c)-(r,c+1); v[(r-1)*N+c] joins (r,c)-(r+1,c). Values 1 = track, 0 = none.
-- P = { N, rows[r], cols[c], A (entry row), B (exit column), given = { [cell] = {u,d,l,r} } }
local E = {}
function E.cell(N, r, c) return (r - 1) * N + c end
-- the four sides of a cell from edge sets (entry and exit count as sides)
function E.sides(P, h, v, r, c)
    local N = P.N
    local i = (r - 1) * N + c
    -- (v[i] or 0): a missing edge in a sparse table is no track, not the entrance or exit
    local up = r > 1 and (v[i - N] or 0) or 0
    local down = r < N and (v[i] or 0) or ((c == P.B) and 1 or 0)
    local left = c > 1 and (h[i - 1] or 0) or ((r == P.A) and 1 or 0)
    local right = c < N and (h[i] or 0) or 0
    return up, down, left, right
end
-- count solutions up to limit; returns count, h, v of the first
function E.solve(P, limit, budget)
    local N = P.N
    local h, v = {}, {}
    local parent = {}
    for i = 1, N * N + 2 do parent[i] = i end
    -- the entrance and the exit are their own nodes: with every square of degree 0 or 2 and no loops,
    -- the track squares then form exactly one path, from the entrance to the exit
    local ENTRY, EXIT = N * N + 1, N * N + 2
    local trail = {}
    local function find(x) while parent[x] ~= x do x = parent[x] end return x end
    local function union(a, b)
        a, b = find(a), find(b)
        if a == b then return false end
        parent[a] = b
        trail[#trail + 1] = a
        return true
    end
    local function undoTo(n) while #trail > n do local a = table.remove(trail) parent[a] = a end end
    local rowCnt, colCnt = {}, {}
    for k = 1, N do rowCnt[k], colCnt[k] = 0, 0 end
    local count, sh, sv, th, tv = 0, nil, nil, nil, nil
    local steps = 0
    local G = P.given or {}
    local function rec(i)
        steps = steps + 1
        if budget and steps > budget then return true end
        if i > N * N then
            for c = 1, N do if colCnt[c] ~= P.cols[c] then return false end end
            count = count + 1
            local a, b = {}, {}
            for k, x in pairs(h) do a[k] = x end
            for k, x in pairs(v) do b[k] = x end
            if count == 1 then sh, sv = a, b else th, tv = a, b end
            return count >= limit
        end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local up = r > 1 and v[i - N] or 0
        local left = c > 1 and h[i - 1] or ((r == P.A) and 1 or 0)
        local g = G[i]
        for right = 0, (c < N and 1 or 0) do
            for down = 0, 1 do
                local okd = r < N or down == ((c == P.B) and 1 or 0)
                local deg = up + left + right + down
                if okd and (deg == 0 or deg == 2) and (not g or (g[1] == up and g[2] == down and g[3] == left and g[4] == right)) then
                    local on = deg == 2 and 1 or 0
                    rowCnt[r] = rowCnt[r] + on
                    colCnt[c] = colCnt[c] + on
                    -- row and column counts still reachable?
                    local ok = rowCnt[r] <= P.rows[r] and rowCnt[r] + (N - c) >= P.rows[r] and colCnt[c] <= P.cols[c] and colCnt[c] + (N - r) >= P.cols[c]
                    if ok and c == N and rowCnt[r] ~= P.rows[r] then ok = false end
                    local mark = #trail
                    if ok and right == 1 and not union(i, i + 1) then ok = false end
                    if ok and down == 1 then
                        if r < N then if not union(i, i + N) then ok = false end
                        else
                            if not union(i, EXIT) then ok = false end
                        end
                    end
                    if ok and c == 1 and r == P.A then if not union(i, ENTRY) then ok = false end end
                    if ok then
                        if c < N then h[i] = right end
                        if r < N then v[i] = down end
                        if rec(i + 1) then return true end
                        h[i], v[i] = nil, nil
                    end
                    undoTo(mark)
                    rowCnt[r] = rowCnt[r] - on
                    colCnt[c] = colCnt[c] - on
                end
            end
        end
        return false
    end
    rec(1)
    return count, sh, sv, steps, th, tv
end
-- a random path from the entry to the exit
local function randomPath(N)
    local A = math.random(N)
    local B = math.random(N)
    local target = math.floor(N * N * (0.38 + math.random() * 0.17))
    local seen, path = {}, {}
    local function idx(r, c) return (r - 1) * N + c end
    local tries = 0
    local function dfs(r, c)
        tries = tries + 1
        if tries > 20000 then return false end
        seen[idx(r, c)] = true
        path[#path + 1] = { r, c }
        if r == N and c == B and #path >= target then return true end
        local dirs = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }
        for k = 4, 2, -1 do local j = math.random(k) dirs[k], dirs[j] = dirs[j], dirs[k] end
        for _, d in ipairs(dirs) do
            local rr, cc = r + d[1], c + d[2]
            if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not seen[idx(rr, cc)] then
                -- don't touch the path sideways (keeps it a clean single line, no adjacent parallel runs that make it ambiguous)
                local touch = 0
                for _, e in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                    local a, b = rr + e[1], cc + e[2]
                    if a >= 1 and a <= N and b >= 1 and b <= N and seen[idx(a, b)] then touch = touch + 1 end
                end
                if touch <= 1 and dfs(rr, cc) then return true end
            end
        end
        seen[idx(r, c)] = nil
        path[#path] = nil
        return false
    end
    if dfs(A, 1) then return A, B, path end
end
function E.generate(N)
    for _ = 1, 200 do
        local A, B, path = randomPath(N)
        if A then
            local h, v = {}, {}
            for k = 1, #path - 1 do
                local a, b = path[k], path[k + 1]
                local i, j = (a[1] - 1) * N + a[2], (b[1] - 1) * N + b[2]
                if i > j then i, j = j, i end
                if j == i + 1 then h[i] = 1 else v[i] = 1 end
            end
            local P = { N = N, A = A, B = B, rows = {}, cols = {}, given = {} }
            for k = 1, N do P.rows[k], P.cols[k] = 0, 0 end
            local on = {}
            for _, p in ipairs(path) do P.rows[p[1]] = P.rows[p[1]] + 1; P.cols[p[2]] = P.cols[p[2]] + 1; on[(p[1] - 1) * N + p[2]] = true end
            local function piece(i)
                local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                local u, d, l, rr = E.sides(P, h, v, r, c)
                return { u, d, l, rr }
            end
            -- the entry and exit pieces are given, like in the printed puzzles
            local ein, eout = (A - 1) * N + 1, (N - 1) * N + B
            P.given[ein] = piece(ein); P.given[eout] = piece(eout)
            local ok = false
            for _ = 1, 30 do
                local n, h1, v1, steps, h2, v2 = E.solve(P, 2, 400000)
                if steps > 400000 then break end
                if n == 1 then ok = true break end
                if n == 0 then break end
                -- of the two answers found, take the one that isn't ours
                local function same(hh, vv)
                    for i = 1, N * N do if (hh[i] or 0) ~= (h[i] or 0) or (vv[i] or 0) ~= (v[i] or 0) then return false end end
                    return true
                end
                if same(h2, v2) then h2, v2 = h1, v1 end
                -- give a track square where the other answer differs
                local diff = {}
                for i = 1, N * N do
                    if on[i] and not P.given[i] then
                        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                        local a, b = piece(i), { E.sides(P, h2, v2, r, c) }
                        if a[1] ~= b[1] or a[2] ~= b[2] or a[3] ~= b[3] or a[4] ~= b[4] then diff[#diff + 1] = i end
                    end
                end
                if #diff == 0 then break end
                local i = diff[math.random(#diff)]
                P.given[i] = piece(i)
            end
            if ok then
                -- drop givens that aren't needed (keeping entry and exit)
                for i in pairs(P.given) do
                    if i ~= ein and i ~= eout then
                        local g = P.given[i]
                        P.given[i] = nil
                        local n, _, _, steps = E.solve(P, 2, 400000)
                        if n ~= 1 or steps > 400000 then P.given[i] = g end
                    end
                end
                P.h, P.v = h, v
                return P
            end
        end
    end
end
return E
