-- Nurimisaki: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- row-by-row solver), and the circles and numbers read the stored answer correctly.
-- Run: luajit apps/kt_nurimisaki.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_nurimisaki.koplugin/engine.lua")

local D4 = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
-- w[i] = 1 unshaded, 0 shaded; outside the board counts as shaded
local function get(N, w, r, c) if r < 0 or r >= N or c < 0 or c >= N then return 0 end return w[r * N + c + 1] end
local function openNbrs(N, w, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local k = 0
    for _, d in ipairs(D4) do if get(N, w, r + d[1], c + d[2]) == 1 then k = k + 1 end end
    return k
end
-- the length of the unshaded line from cell i through its one open neighbour, i included
local function reach(N, w, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    for _, d in ipairs(D4) do
        if get(N, w, r + d[1], c + d[2]) == 1 then
            local len, rr, cc = 1, r + d[1], c + d[2]
            while get(N, w, rr, cc) == 1 do len = len + 1; rr, cc = rr + d[1], cc + d[2] end
            return len
        end
    end
    return 1
end
-- open pieces among rows 0..row: count, and whether one is cut off from that row
local function pieces(N, w, row)
    local seen, cnt, closed = {}, 0, false
    for s = 1, (row + 1) * N do
        if w[s] == 1 and not seen[s] then
            cnt = cnt + 1
            local stack, touch = { s }, false
            seen[s] = true
            while #stack > 0 do
                local i = table.remove(stack)
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                if r == row then touch = true end
                for _, d in ipairs(D4) do
                    local rr, cc = r + d[1], c + d[2]
                    if rr >= 0 and rr <= row and cc >= 0 and cc < N then
                        local j = rr * N + cc + 1
                        if w[j] == 1 and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                    end
                end
            end
            if not touch then closed = true end
        end
    end
    return cnt, closed
end
-- a cell (once all its neighbours are set) follows the cape rule: an open cell with one open neighbour
-- has a circle, and every circle is such a cell
local function capeOK(N, w, circ, i)
    if w[i] ~= 1 then return not circ[i] end
    return (openNbrs(N, w, i) == 1) == (circ[i] ~= nil)
end
local function count(N, circ, limit)
    local w = {}
    local found, sol = 0, nil
    local function rec(i)
        if found >= limit then return end
        if i > N * N then
            for k = N * (N - 1) + 1, N * N do if not capeOK(N, w, circ, k) then return end end
            for k, num in pairs(circ) do if num > 0 and reach(N, w, k) ~= num then return end end
            if pieces(N, w, N - 1) ~= 1 then return end
            found = found + 1
            sol = {}
            for k = 1, N * N do sol[k] = w[k] end
            return
        end
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        for v = 1, 0, -1 do
            if v == 1 or not circ[i] then
                w[i] = v
                local ok = true
                if v == 1 and r > 0 and c > 0 and w[i - 1] == 1 and w[i - N] == 1 and w[i - N - 1] == 1 then ok = false end
                if ok and r > 0 and not capeOK(N, w, circ, i - N) then ok = false end
                if ok and c == N - 1 and r < N - 1 then
                    local cnt, closed = pieces(N, w, r)
                    if closed and cnt > 1 then ok = false end
                end
                if ok then rec(i + 1) end
                w[i] = nil
                if found >= limit then return end
            end
        end
    end
    rec(1)
    return found, sol
end

local t0 = os.clock()
math.randomseed(12)
for _, L in ipairs({ { 5, 150 }, { 6, 50 }, { 7, 8 } }) do
    local N, runs, good, nums = L[1], L[2], 0, 0
    for _ = 1, runs do
        local P = E.generate(N)
        local ok = P ~= nil
        if ok then
            local w = P.sol
            for i = 1, N * N do if not capeOK(N, w, P.circ, i) then ok = false end end
            for i, num in pairs(P.circ) do
                if num > 0 then nums = nums + 1; if reach(N, w, i) ~= num then ok = false end end
            end
            for i = N + 2, N * N do
                if (i - 1) % N > 0 and w[i] == 1 and w[i - 1] == 1 and w[i - N] == 1 and w[i - N - 1] == 1 then ok = false end
            end
            if pieces(N, w, N - 1) ~= 1 then ok = false end
            local m, s = count(N, P.circ, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= w[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: circles and numbers fit, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f numbers per puzzle", N, N, nums / runs))
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
