-- Train Tracks: every generated puzzle has exactly one track, the stored one (counted by an independent
-- solver that walks the track from the entrance), the numbers and given pieces match it, and pieces
-- dropped by the maker were checked to the end. Run: luajit apps/kt_tracks.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_tracks.koplugin/engine.lua")

-- directions: 1 up, 2 down, 3 left, 4 right (the order of a given piece { u, d, l, r })
local DR, DC, BACK = { -1, 1, 0, 0 }, { 0, 0, -1, 1 }, { 2, 1, 4, 3 }
-- independent count: walk from the entrance (into row A from the left) square by square without revisiting,
-- keeping every row and column count within its number, until the track leaves the exit square downwards.
-- A given piece must be entered and left by exactly its two sides; at the end every number is met and every
-- given square was used. Returns the count and the first track as h, v (1 = track).
local function count(P, limit)
    local N = P.N
    local rows, cols, seen = {}, {}, {}
    for k = 1, N do rows[k], cols[k] = 0, 0 end
    local found, first = 0, nil
    local path = {}
    local function sideOf(g, d) return g[d] == 1 end
    -- from the square just entered, can the track still reach the exit, every row and column that is short,
    -- and every given square not yet used, through free squares whose row and column are not yet full?
    local function reachable(r0, c0)
        local mark, stack = { [(r0 - 1) * N + c0] = true }, { (r0 - 1) * N + c0 }
        local rowHit, colHit = {}, {}
        while #stack > 0 do
            local i = table.remove(stack)
            local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
            rowHit[r], colHit[c] = true, true
            for d = 1, 4 do
                local rr, cc = r + DR[d], c + DC[d]
                if rr >= 1 and rr <= N and cc >= 1 and cc <= N then
                    local j = (rr - 1) * N + cc
                    if not mark[j] and not seen[j] and rows[rr] < P.rows[rr] and cols[cc] < P.cols[cc] then
                        mark[j] = true; stack[#stack + 1] = j
                    end
                end
            end
        end
        if not mark[(N - 1) * N + P.B] then return false end
        for k = 1, N do
            if (rows[k] < P.rows[k] and not rowHit[k]) or (cols[k] < P.cols[k] and not colHit[k]) then return false end
        end
        for gi in pairs(P.given) do if not seen[gi] and not mark[gi] then return false end end
        return true
    end
    local function rec(r, c, from)
        if found >= limit then return end
        local i = (r - 1) * N + c
        if seen[i] then return end
        if rows[r] + 1 > P.rows[r] or cols[c] + 1 > P.cols[c] then return end
        local g = P.given[i]
        if g and not sideOf(g, from) then return end
        seen[i] = true; rows[r] = rows[r] + 1; cols[c] = cols[c] + 1
        path[#path + 1] = i
        if not (r == N and c == P.B) and not reachable(r, c) then
            path[#path] = nil
            seen[i] = nil; rows[r] = rows[r] - 1; cols[c] = cols[c] - 1
            return
        end
        for d = 1, 4 do
            if d ~= from and (not g or sideOf(g, d)) then
                if r == N and c == P.B and d == 2 then
                    -- leaving by the exit: everything must add up
                    local ok = true
                    for k = 1, N do if rows[k] ~= P.rows[k] or cols[k] ~= P.cols[k] then ok = false end end
                    for gi in pairs(P.given) do if not seen[gi] then ok = false end end
                    if ok then
                        found = found + 1
                        if not first then
                            first = { h = {}, v = {} }
                            for k = 1, #path - 1 do
                                local a, b = path[k], path[k + 1]
                                if a > b then a, b = b, a end
                                if b == a + 1 then first.h[a] = 1 else first.v[a] = 1 end
                            end
                        end
                    end
                else
                    local rr, cc = r + DR[d], c + DC[d]
                    if rr >= 1 and rr <= N and cc >= 1 and cc <= N then rec(rr, cc, BACK[d]) end
                end
                if found >= limit then break end
            end
        end
        path[#path] = nil
        seen[i] = nil; rows[r] = rows[r] - 1; cols[c] = cols[c] - 1
    end
    rec(P.A, 1, 3)
    return found, first
end

-- the four sides of square (r, c) of a track given as h, v (1 = track, nil or 0 = none); the entrance
-- and the exit count as sides
local function sidesOf(P, h, v, r, c)
    local N, i = P.N, (r - 1) * P.N + c
    local function on(x) return (x or 0) == 1 and 1 or 0 end
    local up = r > 1 and on(v[i - N]) or 0
    local down = r < N and on(v[i]) or ((c == P.B) and 1 or 0)
    local left = c > 1 and on(h[i - 1]) or ((r == P.A) and 1 or 0)
    local right = c < N and on(h[i]) or 0
    return up, down, left, right
end

local t0 = os.clock()
math.randomseed(15)
for _, L in ipairs({ { 6, 150 }, { 8, 40 }, { 10, 8 } }) do
    local N, runs, good, givens = L[1], L[2], 0, 0
    for _ = 1, runs do
        local P = E.generate(N)
        local ok = P ~= nil
        if ok then
            -- numbers and given pieces read the stored track
            local rows, cols = {}, {}
            for k = 1, N do rows[k], cols[k] = 0, 0 end
            for r = 1, N do for c = 1, N do
                local u, d, l, rr = sidesOf(P, P.h, P.v, r, c)
                if u + d + l + rr > 0 then rows[r] = rows[r] + 1; cols[c] = cols[c] + 1 end
                local g = P.given[(r - 1) * N + c]
                if g and (g[1] ~= u or g[2] ~= d or g[3] ~= l or g[4] ~= rr) then ok = false end
            end end
            for k = 1, N do if rows[k] ~= P.rows[k] or cols[k] ~= P.cols[k] then ok = false end end
            for _ in pairs(P.given) do givens = givens + 1 end
            local m, s = count(P, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " tracks") end
            for i = 1, N * N do if not s or (s.h[i] or 0) ~= (P.h[i] or 0) or (s.v[i] or 0) ~= (P.v[i] or 0) then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: numbers and pieces fit, exactly one track, the stored one")
    print(string.format("  %dx%d: %.1f given pieces per puzzle", N, N, givens / runs))
end
-- the counters agree on puzzles with only the entrance and exit pieces given
do
    local agree, multi = 0, 0
    for _ = 1, 40 do
        local P = E.generate(6)
        local ein, eout = (P.A - 1) * 6 + 1, 30 + P.B
        for i in pairs(P.given) do if i ~= ein and i ~= eout then P.given[i] = nil end end
        local a = E.solve(P, 2, 1e8)
        local b = count(P, 2)
        if a == b then agree = agree + 1 end
        if b > 1 then multi = multi + 1 end
    end
    check(agree == 40, "app and test counters agree on 40 6x6 puzzles with only the end pieces (" .. agree .. ", " .. multi .. " with several tracks)")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
