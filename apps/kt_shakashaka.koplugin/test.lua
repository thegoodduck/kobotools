-- Shakashaka: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- solver whose answers are checked shape by shape), numbers fit, and the app's corner rule (used for the
-- red warnings) agrees with a direct "is every white area a rectangle" test. Run: luajit apps/kt_shakashaka.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_shakashaka.koplugin/engine.lua")

-- A square is cut by both diagonals into four quarters: 1 top, 2 right, 3 bottom, 4 left. A triangle with
-- its right angle at corner t (1 top-left, 2 top-right, 3 bottom-right, 4 bottom-left) blackens two of them.
local BLACKQ = { { 1, 4 }, { 1, 2 }, { 3, 2 }, { 3, 4 } }
local function quarterBlack(v, q) -- v: -1 black square, 0 white, 1..4 triangle
    if v == -1 then return true end
    if v == 0 then return false end
    return BLACKQ[v][1] == q or BLACKQ[v][2] == q
end
-- every white area a rectangle (straight or turned 45°)? Each white area is collected quarter by quarter;
-- it is a rectangle when its area fills its bounding box, upright or turned.
local function rectangles(N, g)
    local seen = {}
    local function id(i, q) return i * 4 + q end
    for s = 1, N * N do for sq = 1, 4 do
        if not quarterBlack(g[s], sq) and not seen[id(s, sq)] then
            local stack = { { s, sq } }
            seen[id(s, sq)] = true
            local cnt = 0
            local x0, x1, y0, y1, u0, u1, w0, w1 = 1e9, -1e9, 1e9, -1e9, 1e9, -1e9, 1e9, -1e9
            while #stack > 0 do
                local t = table.remove(stack)
                local i, q = t[1], t[2]
                cnt = cnt + 1
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                -- the quarter's corners: the square's centre and two corners
                local pts = { { c + 0.5, r + 0.5 } }
                if q == 1 then pts[2], pts[3] = { c, r }, { c + 1, r }
                elseif q == 2 then pts[2], pts[3] = { c + 1, r }, { c + 1, r + 1 }
                elseif q == 3 then pts[2], pts[3] = { c, r + 1 }, { c + 1, r + 1 }
                else pts[2], pts[3] = { c, r }, { c, r + 1 } end
                for _, p in ipairs(pts) do
                    local x, y = p[1], p[2]
                    x0, x1, y0, y1 = math.min(x0, x), math.max(x1, x), math.min(y0, y), math.max(y1, y)
                    u0, u1, w0, w1 = math.min(u0, x + y), math.max(u1, x + y), math.min(w0, x - y), math.max(w1, x - y)
                end
                -- neighbours: the two quarters beside it in the same square, and the one across its outer side
                local nb = { { i, q % 4 + 1 }, { i, (q + 2) % 4 + 1 } }
                if q == 1 and r > 0 then nb[3] = { i - N, 3 } end
                if q == 3 and r < N - 1 then nb[3] = { i + N, 1 } end
                if q == 4 and c > 0 then nb[3] = { i - 1, 2 } end
                if q == 2 and c < N - 1 then nb[3] = { i + 1, 4 } end
                for _, m in ipairs(nb) do
                    if not quarterBlack(g[m[1]], m[2]) and not seen[id(m[1], m[2])] then
                        seen[id(m[1], m[2])] = true; stack[#stack + 1] = m
                    end
                end
            end
            local area = cnt / 4
            local upright = math.abs(area - (x1 - x0) * (y1 - y0)) < 1e-9
            local turned = math.abs(area - (u1 - u0) * (w1 - w0) / 2) < 1e-9
            if not upright and not turned then return false end
        end
    end end
    return true
end
-- local test at a grid point: going round it, the white angle between black edges must be 90°, 180° or a
-- full turn. Each square round the point gives two 45° slices: { slice next to its horizontal side,
-- slice next to its vertical side }, black or not. Outside the board counts as black.
local function slicesAt(v, corner) -- corner of the square at the point: 1 TL, 2 TR, 3 BR, 4 BL
    if v == nil or v == -1 then return true, true end
    if v == 0 then return false, false end
    local opp = (corner + 1) % 4 + 1
    if v == corner then return true, true end
    if v == opp then return false, false end
    -- a hypotenuse end: the slice along the side shared with the right-angle corner is black
    local sameRow = (corner == 1 and v == 2) or (corner == 2 and v == 1) or (corner == 3 and v == 4) or (corner == 4 and v == 3)
    return sameRow, not sameRow
end
local function pointOK(N, g, r, c) -- point below-right of square (r, c), r and c from 0 to N
    local function at(rr, cc) if rr < 1 or rr > N or cc < 1 or cc > N then return nil end return g[(rr - 1) * N + cc] end
    -- round the point clockwise from north: NE square (vertical slice, then horizontal), SE, SW, NW
    local ne_h, ne_v = slicesAt(at(r, c + 1), 4)
    local se_h, se_v = slicesAt(at(r + 1, c + 1), 1)
    local sw_h, sw_v = slicesAt(at(r + 1, c), 2)
    local nw_h, nw_v = slicesAt(at(r, c), 3)
    local ring = { ne_v, ne_h, se_h, se_v, sw_v, sw_h, nw_h, nw_v }
    local s
    for k = 1, 8 do if ring[k] then s = k break end end
    if not s then return true end
    local run = 0
    for d = 1, 8 do
        if ring[(s + d - 1) % 8 + 1] then
            if run ~= 0 and run ~= 2 and run ~= 4 then return false end
            run = 0
        else run = run + 1 end
    end
    return true
end
local function count(P, limit)
    local N = P.N
    local g = {}
    for i = 1, N * N do if P.black[i] then g[i] = -1 end end
    local function tri(i) return g[i] and g[i] > 0 end
    local found, sol = 0, nil
    local function numbersOK(i, final)
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local p, q = r + d[1], c + d[2]
            local j = (p - 1) * N + q
            if p >= 1 and p <= N and q >= 1 and q <= N and P.black[j] and P.black[j] >= 0 then
                local t, open = 0, 0
                for _, e in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                    local a, b = p + e[1], q + e[2]
                    if a >= 1 and a <= N and b >= 1 and b <= N then
                        local k = (a - 1) * N + b
                        if g[k] == nil then open = open + 1 elseif tri(k) then t = t + 1 end
                    end
                end
                if t > P.black[j] or t + open < P.black[j] then return false end
            end
        end
        return true
    end
    local function rec(i)
        if found >= limit then return end
        if i > N * N then
            for c = 0, N do if not pointOK(N, g, N, c) then return end end
            if not rectangles(N, g) then return end
            found = found + 1
            sol = {}
            for k = 1, N * N do sol[k] = g[k] end
            return
        end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local opts = P.black[i] and { -1 } or { 0, 1, 2, 3, 4 }
        for _, v in ipairs(opts) do
            g[i] = v
            -- the point above-left of this square is settled now, and at the row's end the one above-right
            local ok = pointOK(N, g, r - 1, c - 1) and (c < N or pointOK(N, g, r - 1, c)) and numbersOK(i)
            if ok then rec(i + 1) end
            if found >= limit then break end
        end
        if not P.black[i] then g[i] = nil end
        if P.black[i] then g[i] = -1 end
    end
    rec(1)
    return found, sol
end

local t0 = os.clock()
math.randomseed(16)
-- the app's corner rule agrees with the shape test, on generated answers and on answers with one square changed
do
    local agree, total, valid = 0, 0, 0
    local function appOK(N, g)
        local function get(r, c)
            if r < 1 or r > N or c < 1 or c > N then return nil, true end
            local v = g[(r - 1) * N + c]
            if v == -1 then return nil, true end
            return v, false
        end
        for r = 0, N do for c = 0, N do if not E.vertexOK(get, r, c) then return false end end end
        return true
    end
    for _ = 1, 30 do
        local N = 6
        local P = E.generate(N)
        local g = {}
        for i = 1, N * N do g[i] = P.black[i] and -1 or P.sol[i] end
        for k = 0, 20 do
            local i, keep = math.random(N * N), nil
            if k > 0 and g[i] ~= -1 then keep = g[i]; g[i] = (g[i] + math.random(4)) % 5 end
            local mine = rectangles(N, g)
            total = total + 1
            if mine then valid = valid + 1 end
            if appOK(N, g) == mine then agree = agree + 1 end
            if keep then g[i] = keep end
        end
    end
    print("  corner rule: " .. agree .. "/" .. total .. " agree, " .. valid .. " valid")
    check(agree == total, "the app's corner rule matches the rectangle test on " .. total .. " fillings, " .. valid .. " of them valid (" .. agree .. ")")
end
for _, L in ipairs({ { 6, 60 }, { 7, 25 }, { 8, 8 } }) do
    local N, runs, good, nums = L[1], L[2], 0, 0
    for _ = 1, runs do
        local P = E.generate(N)
        local ok = P ~= nil
        if ok then
            local g = {}
            for i = 1, N * N do g[i] = P.black[i] and -1 or P.sol[i] end
            if not rectangles(N, g) then ok = false end
            for i, num in pairs(P.black) do
                if num >= 0 then
                    nums = nums + 1
                    local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                    local t = 0
                    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                        local p, q = r + d[1], c + d[2]
                        if p >= 1 and p <= N and q >= 1 and q <= N and (g[(p - 1) * N + q] or 0) > 0 then t = t + 1 end
                    end
                    if t ~= num then ok = false end
                end
            end
            local m, s = count(P, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= g[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: rectangles, numbers fit, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f numbers per puzzle", N, N, nums / runs))
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
