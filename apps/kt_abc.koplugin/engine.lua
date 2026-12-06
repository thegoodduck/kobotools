-- Easy as ABC: N×N grid, letters 1..L once in each row and column, the rest blank (0).
-- Clues: top[c], bottom[c], left[r], right[r] = first letter seen from that side (0 = no clue).
local E = {}
-- all rows of length N holding each of 1..L exactly once
function E.rowsFor(N, L)
    local out, row, used = {}, {}, {}
    local function rec(i, placed)
        if i > N then if placed == L then local t = {} for k = 1, N do t[k] = row[k] end out[#out + 1] = t end return end
        if N - i + 1 > L - placed then row[i] = 0; rec(i + 1, placed) end
        for v = 1, L do if not used[v] then used[v] = true; row[i] = v; rec(i + 1, placed + 1); used[v] = false end end
    end
    rec(1, 0)
    return out
end
local function first(row, N, rev)
    if rev then for k = N, 1, -1 do if row[k] ~= 0 then return row[k] end end
    else for k = 1, N do if row[k] ~= 0 then return row[k] end end end
end
E.first = first
-- count solutions (up to limit). P = { N, L, top, bottom, left, right, given = {[r*16+c] = v} }
-- rows are filled in any order: always the one with the fewest candidates that still fit
function E.solve(P, limit, rand, rowsCache)
    local N, L = P.N, P.L
    local all = rowsCache or E.rowsFor(N, L)
    local cand = {}
    for r = 1, N do
        local list = {}
        for _, row in ipairs(all) do
            local ok = (P.left[r] == 0 or first(row, N) == P.left[r]) and (P.right[r] == 0 or first(row, N, true) == P.right[r])
            if ok and P.given then
                for c = 1, N do local g = P.given[r * 16 + c] if g and row[c] ~= g then ok = false break end end
            end
            if ok then list[#list + 1] = row end
        end
        if rand then for k = #list, 2, -1 do local j = math.random(k) list[k], list[j] = list[j], list[k] end end
        cand[r] = list
    end
    local colRow = {}
    for c = 1, N do colRow[c] = {} end
    local blanks = {}
    for c = 1, N do blanks[c] = 0 end
    local grid, done = {}, {}
    local count, sol = 0, nil
    local top, bottom = P.top, P.bottom
    local function fits(r, row)
        for c = 1, N do
            local w = row[c]
            local cr = colRow[c]
            if w ~= 0 then
                if cr[w] then return false end
                local v = top[c]
                if v ~= 0 then
                    if w == v then for u = 1, L do local rr = cr[u] if rr and rr < r then return false end end
                    elseif cr[v] and cr[v] > r then return false end
                end
                v = bottom[c]
                if v ~= 0 then
                    if w == v then for u = 1, L do local rr = cr[u] if rr and rr > r then return false end end
                    elseif cr[v] and cr[v] < r then return false end
                end
            elseif blanks[c] >= N - L then return false end
        end
        return true
    end
    local function rec(depth)
        if depth > N then
            count = count + 1
            if count == 1 then sol = {} for k = 1, N do sol[k] = grid[k] end end
            return count >= limit
        end
        -- choose the row with the fewest fitting candidates
        local bestR, bestList
        for r = 1, N do
            if not done[r] then
                local list = {}
                for _, row in ipairs(cand[r]) do
                    if fits(r, row) then list[#list + 1] = row; if bestList and #list >= #bestList then break end end
                end
                if not bestList or #list < #bestList then bestR, bestList = r, list end
                if #list == 0 then return false end
            end
        end
        local r = bestR
        done[r] = true
        for _, row in ipairs(bestList) do
            if fits(r, row) then
                for c = 1, N do local w = row[c] if w ~= 0 then colRow[c][w] = r else blanks[c] = blanks[c] + 1 end end
                grid[r] = row
                local stop = rec(depth + 1)
                for c = 1, N do local w = row[c] if w ~= 0 then colRow[c][w] = nil else blanks[c] = blanks[c] - 1 end end
                grid[r] = nil
                if stop then done[r] = nil return true end
            end
        end
        done[r] = nil
        return false
    end
    rec(1)
    return count, sol
end
function E.clues(sol, N)
    local P = { top = {}, bottom = {}, left = {}, right = {} }
    for i = 1, N do
        P.left[i] = first(sol[i], N) or 0
        P.right[i] = first(sol[i], N, true) or 0
        local col = {}
        for r = 1, N do col[r] = sol[r][i] end
        P.top[i] = first(col, N) or 0
        P.bottom[i] = first(col, N, true) or 0
    end
    return P
end
function E.generate(N, L)
    local all = E.rowsFor(N, L)
    for _ = 1, 30 do
        local empty = { N = N, L = L, top = {}, bottom = {}, left = {}, right = {} }
        for i = 1, N do empty.top[i], empty.bottom[i], empty.left[i], empty.right[i] = 0, 0, 0, 0 end
        local _, sol = E.solve(empty, 1, true, all)
        local P = E.clues(sol, N)
        P.N, P.L, P.given = N, L, {}
        -- add givens where another solution differs, until unique
        local guard = 0
        while guard < 20 do
            guard = guard + 1
            local cnt, other = E.solve(P, 2, true, all)
            if cnt == 1 then break end
            -- 'other' is a random solution; if it is the real one, try again
            local diff = {}
            for r = 1, N do for c = 1, N do if other[r][c] ~= sol[r][c] then diff[#diff + 1] = { r, c } end end end
            if #diff > 0 then
                local d = diff[math.random(#diff)]
                P.given[d[1] * 16 + d[2]] = sol[d[1]][d[2]]
            end
        end
        if E.solve(P, 2, false, all) == 1 then
            local keys = {}
            for _, side in ipairs({ "top", "bottom", "left", "right" }) do for i = 1, N do keys[#keys + 1] = { side, i } end end
            for i = #keys, 2, -1 do local j = math.random(i) keys[i], keys[j] = keys[j], keys[i] end
            for _, k in ipairs(keys) do
                local v = P[k[1]][k[2]]
                if v ~= 0 then
                    P[k[1]][k[2]] = 0
                    if E.solve(P, 2, false, all) ~= 1 then P[k[1]][k[2]] = v end
                end
            end
            for key, v in pairs(P.given) do
                P.given[key] = nil
                if E.solve(P, 2, false, all) ~= 1 then P.given[key] = v end
            end
            P.sol = sol
            return P
        end
    end
end
return E
