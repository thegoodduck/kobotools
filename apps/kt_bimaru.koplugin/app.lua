-- Bimaru: Battleship puzzle: find the hidden fleet from row and column counts. Levels 6x6 to 10x10
-- ENGINE START
local function bmFleet(N) return N <= 6 and { 3, 2, 2, 1, 1 } or (N <= 8 and { 4, 3, 2, 2, 1, 1, 1 } or { 4, 3, 3, 2, 2, 2, 1, 1, 1, 1 }) end
-- a random fleet: ship[r][c] true on ship squares; ships never touch, not even at corners
local function bmPlace(N, fleet)
    local ship
    for _ = 1, 200 do
        ship = {}
        for r = 1, N do ship[r] = {} end
        local ok = true
        for _, len in ipairs(fleet) do
            local placed = false
            for _ = 1, 300 do
                local h = math.random(2) == 1
                local r, c = math.random(N - (h and 0 or len - 1)), math.random(N - (h and len - 1 or 0))
                local free = true
                for k = 0, len - 1 do
                    local rr, cc2 = r + (h and 0 or k), c + (h and k or 0)
                    for dr = -1, 1 do for dc = -1, 1 do if ship[rr + dr] and ship[rr + dr][cc2 + dc] then free = false end end end
                end
                if free then for k = 0, len - 1 do ship[r + (h and 0 or k)][c + (h and k or 0)] = true end placed = true; break end
            end
            if not placed then ok = false; break end
        end
        if ok then break end
    end
    return ship
end
-- count fleets that fit the row/column counts and the hints (hint[r][c]: 1 ship, 2 water), up to limit;
-- also returns one (as ship squares) that differs from avoid. Decides squares in reading order: rows and
-- columns keep their counts reachable, ships stay straight and apart, and each finished ship must still fit
-- the fleet.
local function bmCount(N, rc, cc, fleet, hint, limit, avoid)
    local want, used, maxLen = {}, {}, 0
    for _, l in ipairs(fleet) do want[l] = (want[l] or 0) + 1; maxLen = math.max(maxLen, l) end
    for l = 1, maxLen do used[l] = 0; want[l] = want[l] or 0 end
    local v, hrun, vrun, rowN, colN = {}, {}, {}, {}, {}
    for r = 0, N + 1 do v[r], hrun[r], vrun[r] = {}, {}, {} end
    for i = 1, N do rowN[i], colN[i] = 0, 0 end
    local count, other = 0, nil
    local function ship(r, c) return v[r][c] == 1 end
    -- ship ending at (r,c) when the square after it (right if horiz, below if not) is water or the edge
    local function finished(r, c, horiz)
        if not ship(r, c) then return 0 end
        if horiz then
            if hrun[r][c] > 1 then return hrun[r][c] end
            return 0 -- a lone square here ends downwards, not sideways
        end
        if vrun[r][c] > 1 then return vrun[r][c] end
        if ship(r, c - 1) or ship(r, c + 1) then return 0 end -- part of a sideways ship
        if c < N and v[r][c + 1] == nil then return -1 end -- its right side is not known yet
        return 1
    end
    local pend = {} -- lone squares whose right side was unknown when their bottom closed: { r, c }
    local function take(L, d)
        if L <= 0 then return true end
        used[L] = used[L] + d
        return d < 0 or used[L] <= want[L]
    end
    local function rec(k)
        if count >= limit then return end
        if k > N * N then
            -- the bottom row's squares end downwards at the edge
            local got = {}
            for c = 1, N do
                local L = finished(N, c, false)
                if L > 0 then got[#got + 1] = L end
            end
            local ok = true
            for _, L in ipairs(got) do if not take(L, 1) then ok = false end end
            if ok then for l = 1, maxLen do if used[l] ~= want[l] then ok = false end end end
            for _, L in ipairs(got) do take(L, -1) end
            if not ok then return end
            count = count + 1
            if avoid and not other then
                for r = 1, N do for c = 1, N do if ship(r, c) ~= (avoid[r][c] or false) then
                    other = {}
                    for rr = 1, N do other[rr] = {} for c2 = 1, N do other[rr][c2] = ship(rr, c2) or nil end end
                    return
                end end end
            end
            return
        end
        local r, c = math.floor((k - 1) / N) + 1, (k - 1) % N + 1
        for val = 1, 0, -1 do
            local h = hint[r][c]
            local ok = not (h == 1 and val == 0) and not (h == 2 and val == 1)
            if ok and val == 1 then
                ok = rowN[r] < rc[r] and colN[c] < cc[c] and not ship(r - 1, c - 1) and not ship(r - 1, c + 1)
                    and not (ship(r, c - 1) and ship(r - 1, c))
                if ok then
                    hrun[r][c] = ship(r, c - 1) and hrun[r][c - 1] + 1 or 1
                    vrun[r][c] = ship(r - 1, c) and vrun[r - 1][c] + 1 or 1
                    ok = hrun[r][c] <= maxLen and vrun[r][c] <= maxLen
                end
            elseif ok then
                ok = rowN[r] + (N - c) >= rc[r] and colN[c] + (N - r) >= cc[c]
            end
            if ok and c == N then ok = rowN[r] + val == rc[r] end
            if ok then
                v[r][c] = val
                rowN[r], colN[c] = rowN[r] + val, colN[c] + val
                -- ships that end here: sideways (left of a water square, or this ship square at the edge)
                -- and downwards (above a water square)
                local ends = {}
                if val == 0 then
                    ends[#ends + 1] = finished(r, c - 1, true)
                    local L = finished(r - 1, c, false)
                    if L == -1 then L = 0 end -- (cannot happen: the square right of (r-1,c) is decided)
                    ends[#ends + 1] = L
                elseif c == N then
                    ends[#ends + 1] = finished(r, c, true)
                end
                local good = true
                for i = 1, #ends do if not take(ends[i], 1) then good = false end end
                if good then rec(k + 1) end
                for i = 1, #ends do take(ends[i], -1) end
                rowN[r], colN[c] = rowN[r] - val, colN[c] - val
                v[r][c] = nil
                if count >= limit then return end
            end
        end
    end
    rec(1)
    return count, other
end
-- a puzzle with one answer: a few hint squares, then more hints where a second fleet differs
local function bmMake(N, level, budget)
    local t0 = os.clock()
    local fleet = bmFleet(N)
    local ship, hint
    while true do
        ship = bmPlace(N, fleet)
        local rc, cc = {}, {}
        for i = 1, N do rc[i], cc[i] = 0, 0 end
        for r = 1, N do for c = 1, N do if ship[r][c] then rc[r] = rc[r] + 1; cc[c] = cc[c] + 1 end end end
        hint = {}
        for r = 0, N + 1 do hint[r] = {} end
        for _ = 1, math.max(1, 4 - math.floor(level / 3)) do
            local r, c = math.random(N), math.random(N)
            hint[r][c] = ship[r][c] and 1 or 2
        end
        local placedAll = true
        local nS = 0
        for _, l in ipairs(fleet) do nS = nS + l end
        local got = 0
        for i = 1, N do got = got + rc[i] end
        if got ~= nS then placedAll = false end -- the random placer gave up: try again
        while placedAll do
            local n, other = bmCount(N, rc, cc, fleet, hint, 2, ship)
            if n == 1 then return ship, rc, cc, hint, fleet, true end
            if not other or os.clock() - t0 > budget then break end
            -- a square from the highest row where they differ (the solver works top down, so that helps it most)
            local diff = {}
            for r = 1, N do
                for c = 1, N do if (other[r][c] or false) ~= (ship[r][c] or false) then diff[#diff + 1] = { r, c } end end
                if #diff > 0 then break end
            end
            local p = diff[math.random(#diff)]
            hint[p[1]][p[2]] = ship[p[1]][p[2]] and 1 or 2
        end
        if os.clock() - t0 > budget then return ship, rc, cc, hint, fleet, false end
    end
end
-- the player's grid g (1 ship, 2 water): row/column counts right, straight ships never touching, the fleet's lengths
local function bmSolved(N, g, rc, cc, fleet)
    for i = 1, N do
        local nr, nc = 0, 0
        for k = 1, N do if g[i][k] == 1 then nr = nr + 1 end if g[k][i] == 1 then nc = nc + 1 end end
        if nr ~= rc[i] or nc ~= cc[i] then return false end
    end
    local seen, lens = {}, {}
    for r = 1, N do for c = 1, N do
        if g[r][c] == 1 then
            for _, d in ipairs({ { 1, 1 }, { 1, -1 } }) do if g[r + d[1]] and g[r + d[1]][c + d[2]] == 1 then return false end end
            if not seen[r * 100 + c] then
                local len, rr, cc2 = 0, r, c
                local horiz = g[r][c + 1] == 1
                if horiz and g[r + 1] and g[r + 1][c] == 1 then return false end
                while g[rr] and g[rr][cc2] == 1 do seen[rr * 100 + cc2] = true; len = len + 1; if horiz then cc2 = cc2 + 1 else rr = rr + 1 end end
                lens[#lens + 1] = len
            end
        end
    end end
    table.sort(lens)
    local f = {}
    for i, l in ipairs(fleet) do f[i] = l end
    table.sort(f)
    if #lens ~= #f then return false end
    for i = 1, #f do if lens[i] ~= f[i] then return false end end
    return true
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bimaru")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end
    local N, ship, g, rc, cc, hints, fleet, G
    local function setup()
        N = math.min(10, 5 + level)
        -- a fleet with counts and hints that have exactly one answer, so it can be reasoned out without guessing
        local hint
        ship, rc, cc, hint, fleet = bmMake(N, level, 4)
        g, hints = {}, {}
        for r = 1, N do g[r] = {} for c = 1, N do
            g[r][c] = 0
            if hint[r][c] then hints[r * 100 + c] = true; g[r][c] = hint[r][c] end
        end end
    end
    local function solved() return bmSolved(N, g, rc, cc, fleet) end
    local function status() G.set(solved() and ("Fleet found! Level " .. level .. " → Next") or ("Level " .. level .. "  fleet: " .. table.concat(fleet, "+") .. "  tap: ship / water / clear")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N + 1, N + 1)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            local v = g[r][c]
            K.box(bb, ax, ay, gr.cell, gr.cell, v == 2 and K.C.lblue or K.WHITE, K.GRAY, 1)
            if v == 1 then K.rbox(bb, ax + 6, ay + 6, gr.cell - 12, gr.cell - 12, hints[r * 100 + c] and K.BLACK or K.C.navy, false, 0, 10) end
            if v == 2 then K.drawText(bb, "≈", math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, K.C.blue, true) end
        end end
        for i = 1, N do
            local nr, nc = 0, 0
            for k = 1, N do if g[i][k] == 1 then nr = nr + 1 end if g[k][i] == 1 then nc = nc + 1 end end
            local ax, ay = gr.xy(i, N + 1)
            K.drawText(bb, rc[i], math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, nr == rc[i] and K.C.green or (nr > rc[i] and K.C.red or K.BLACK), true)
            ax, ay = gr.xy(N + 1, i)
            K.drawText(bb, cc[i], math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, nc == cc[i] and K.C.green or (nc > cc[i] and K.C.red or K.BLACK), true)
        end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N + 1, N + 1)
        local r, c = gr.hit(tx, ty)
        if not r or r > N or c > N or hints[r * 100 + c] then return end
        g[r][c] = (g[r][c] + 1) % 3
        local ok = solved()
        if ok then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(ok)
    end
    setup()
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "bimaru",
        get = function() if solved() then return nil end return { level = level, N = N, ship = ship, g = g, rc = rc, cc = cc, hints = hints, fleet = fleet } end,
        set = function(t)
            -- a damaged saved game is dropped for the new one: check everything before using any of it
            if t.level ~= level or t.N ~= N or type(t.g) ~= "table" or type(t.ship) ~= "table" or type(t.rc) ~= "table" or type(t.cc) ~= "table" or type(t.fleet) ~= "table" then return false end
            if t.hints ~= nil and type(t.hints) ~= "table" then return false end
            for i = 1, N do
                if type(t.g[i]) ~= "table" or not okn(t.rc[i], 0, N) or not okn(t.cc[i], 0, N) then return false end
                if t.ship[i] ~= nil and type(t.ship[i]) ~= "table" then return false end
                for k = 1, N do if not okn(t.g[i][k], 0, 2) then return false end end
            end
            if #t.fleet == 0 then return false end
            for _, len in ipairs(t.fleet) do if not okn(len, 1, N) then return false end end
            N, ship, g, rc, cc, hints, fleet = t.N, t.ship, t.g, t.rc, t.cc, t.hints or {}, t.fleet; for r = 1, N do ship[r] = ship[r] or {} end end },
        title = "Bimaru", color = K.C.navy, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Fill water", callback = function()
            for r = 1, N do local n = 0 for c = 1, N do if g[r][c] == 1 then n = n + 1 end end if n == rc[r] then for c = 1, N do if g[r][c] == 0 then g[r][c] = 2 end end end end
            for c = 1, N do local n = 0 for r = 1, N do if g[r][c] == 1 then n = n + 1 end end if n == cc[c] then for r = 1, N do if g[r][c] == 0 then g[r][c] = 2 end end end end
            status(); G.redraw() end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do if not hints[r * 100 + c] then g[r][c] = 0 end end end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Bimaru", "A fleet of ships (lengths shown above) hides in the grid. Ships are straight lines, never touching each other, not even diagonally. Numbers give how many ship cells are in each row and column. Black cells are given. Tap: ship → water → empty.") end } } } }
    status(); G.show()
end
