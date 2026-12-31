-- Heyawake: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- row-by-row solver), rooms are rectangles covering the board, and the numbers match the answer.
-- Run: luajit apps/kt_heyawake.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_heyawake.koplugin/engine.lua")

-- white pieces among rows 0..row; true when one is cut off from that row while there are others
local function cutOff(N, g, row)
    local seen, pieces, closed = {}, 0, false
    for s = 1, (row + 1) * N do
        if g[s] == 0 and not seen[s] then
            pieces = pieces + 1
            local stack, touch = { s }, false
            seen[s] = true
            while #stack > 0 do
                local i = table.remove(stack)
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                if r == row then touch = true end
                for _, j in ipairs({ r > 0 and i - N, r < row and i + N, c > 0 and i - 1, c < N - 1 and i + 1 }) do
                    if j and g[j] == 0 and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                end
            end
            if not touch then closed = true end
        end
    end
    return closed and pieces > 1, pieces
end
-- independent count. g: 1 shaded, 0 white. A white line is checked when it ends (at a shaded square or the
-- edge): it may cross at most one room border. Room numbers are checked when the room's last square is set.
local function count(N, room, clue, limit)
    local g = {}
    local last, size = {}, {}
    for i = 1, N * N do last[room[i]] = i; size[room[i]] = (size[room[i]] or 0) + 1 end
    local function borders(cells)
        local b = 0
        for k = 2, #cells do if room[cells[k]] ~= room[cells[k - 1]] then b = b + 1 end end
        return b
    end
    -- the white run ending just before cell j (exclusive), going back by step
    local function runBack(j, step, stopAtEdge)
        local cells = {}
        local k = j
        while true do
            k = k - step
            if k < 1 or stopAtEdge(k) or g[k] ~= 0 then break end
            table.insert(cells, 1, k)
        end
        return cells
    end
    local found, sol = 0, nil
    local function rec(i)
        if found >= limit then return end
        if i > N * N then
            -- lines that reach the bottom edge
            for c = 1, N do
                local cells = runBack(N * N + c, N, function() return false end)
                if borders(cells) > 1 then return end
            end
            local _, pieces = cutOff(N, g, N - 1)
            if pieces ~= 1 then return end -- all white squares one group
            found = found + 1
            sol = {}
            for k = 1, N * N do sol[k] = g[k] end
            return
        end
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        for v = 0, 1 do
            g[i] = v
            local ok = true
            if v == 1 and ((c > 0 and g[i - 1] == 1) or (r > 0 and g[i - N] == 1)) then ok = false end
            if ok and v == 1 then
                -- this shaded square ends the white lines to its left and above
                local left = runBack(i, 1, function(k) return (k - 1) % N == N - 1 end)
                local up = runBack(i, N, function() return false end)
                if borders(left) > 1 or borders(up) > 1 then ok = false end
            end
            if ok and c == N - 1 then
                local left = runBack(i + 1, 1, function(k) return (k - 1) % N == N - 1 and k ~= i end)
                if borders(left) > 1 then ok = false end
            end
            if ok and clue[room[i]] then
                -- shaded so far may not pass the number, nor fall short with the room's unset squares added
                local m, open = 0, 0
                for k = 1, N * N do
                    if room[k] == room[i] then
                        if k > i then open = open + 1 elseif g[k] == 1 then m = m + 1 end
                    end
                end
                if m > clue[room[i]] or m + open < clue[room[i]] then ok = false end
            end
            if ok and c == N - 1 and r < N - 1 and cutOff(N, g, r) then ok = false end
            if ok then rec(i + 1) end
            g[i] = nil
            if found >= limit then return end
        end
    end
    rec(1)
    return found, sol
end
local function rectangles(N, room, nrooms)
    for k = 1, nrooms do
        local r0, r1, c0, c1, m = 99, -1, 99, -1, 0
        for i = 1, N * N do
            if room[i] == k then
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                r0, r1, c0, c1, m = math.min(r0, r), math.max(r1, r), math.min(c0, c), math.max(c1, c), m + 1
            end
        end
        if m == 0 or m ~= (r1 - r0 + 1) * (c1 - c0 + 1) then return false end
    end
    return true
end

local t0 = os.clock()
local ctime = 0
math.randomseed(4)
for _, L in ipairs({ { 6, 0.35, 100 }, { 7, 0.6, 30 }, { 8, 1, 4 }, { 9, 1, 1 } }) do
    local N, runs, good, nums = L[1], L[3], 0, 0
    for _ = 1, runs do
        local room, rects, clue, sol = E.generate(N, L[2])
        local ok = room ~= nil
        if ok then
            ok = rectangles(N, room, #rects)
            for k = 1, #rects do
                if clue[k] then
                    nums = nums + 1
                    local m = 0
                    for i = 1, N * N do if room[i] == k and sol[i] == 1 then m = m + 1 end end
                    if m ~= clue[k] then ok = false end
                end
            end
            local tc = os.clock()
            local m, s = count(N, room, clue, 2)
            ctime = ctime + os.clock() - tc
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= sol[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: rectangle rooms, numbers fit, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f numbers per puzzle, count %.1f s", N, N, nums / runs, ctime))
    ctime = 0
end
-- the app's line rule (E.longRuns, used for the red warning) agrees with a hand-made case
do
    local N = 4
    local room = { 1, 1, 2, 3, 1, 1, 2, 3, 4, 4, 4, 4, 4, 4, 4, 4 }
    local g = { 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    local runs = E.longRuns(N, room, g)
    check(#runs == 1 and #runs[1] == 4, "a white row through rooms 1, 2 and 3 is the one long line found")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
