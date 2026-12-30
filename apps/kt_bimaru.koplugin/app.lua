-- Bimaru: Battleship puzzle: find the hidden fleet from row and column counts. Levels 6x6 to 10x10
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
        fleet = N <= 6 and { 3, 2, 2, 1, 1 } or (N <= 8 and { 4, 3, 2, 2, 1, 1, 1 } or { 4, 3, 3, 2, 2, 2, 1, 1, 1, 1 })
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
        rc, cc, g, hints = {}, {}, {}, {}
        for i = 1, N do rc[i], cc[i], g[i] = 0, 0, {} end
        for r = 1, N do for c = 1, N do if ship[r][c] then rc[r] = rc[r] + 1; cc[c] = cc[c] + 1 end g[r][c] = 0 end end
        for _ = 1, math.max(1, 4 - math.floor(level / 3)) do
            local r, c = math.random(N), math.random(N)
            hints[r * 100 + c] = true; g[r][c] = ship[r][c] and 1 or 2
        end
    end
    local function solved()
        -- any valid fleet counts: row/col totals, no diagonal contact, straight ships matching the fleet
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
        local f = K.copy(fleet); table.sort(f)
        if #lens ~= #f then return false end
        for i = 1, #f do if lens[i] ~= f[i] then return false end end
        return true
    end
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
