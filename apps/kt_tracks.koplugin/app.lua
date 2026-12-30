-- Train Tracks: lay one track from the entrance to the exit; the numbers count track squares per row and column
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("tracks")
    local SIZES = { 6, 8, 10 }
    local LEVELS = { "Easy 6×6", "Medium 8×8", "Hard 10×10" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local N, P, uh, uv, cross, undo, done, showErr
    local G

    local function full(t) local o = {} for i = 1, N * N do o[i] = t and t[i] or 0 end return o end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done or not P then st:delSetting("game")
        else
            local g = {}
            for i, x in pairs(P.given) do g[#g + 1] = { i, x } end
            local cx = {}
            for i in pairs(cross) do cx[#cx + 1] = i end
            st:saveSetting("game", { N = N, A = P.A, B = P.B, rows = P.rows, cols = P.cols, given = g, sh = full(P.h), sv = full(P.v), uh = uh, uv = uv, cross = cx })
        end
        st:flush()
    end
    local function locked(i) return P.given[i] ~= nil end
    -- set the user edges from the given pieces
    local function applyGiven()
        for i, g in pairs(P.given) do
            local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
            if r > 1 then uv[i - N] = g[1] end
            if r < N then uv[i] = g[2] end
            if c > 1 then uh[i - 1] = g[3] end
            if c < N then uh[i] = g[4] end
        end
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.busy("Laying out a " .. N .. "×" .. N .. " track…", function() return E.generate(N) end, function(p)
            P = p
            P.h, P.v = full(p.h), full(p.v)
            uh, uv, cross = full(), full(), {}
            applyGiven()
            undo, done, showErr = {}, false, false
            save()
            if after then after() end
        end)
    end
    local function sides(r, c) return E.sides(P, uh, uv, r, c) end
    local function counts()
        local rows, cols, bad = {}, {}, {}
        for k = 1, N do rows[k], cols[k] = 0, 0 end
        for r = 1, N do for c = 1, N do
            local u, d, l, rr = sides(r, c)
            local deg = u + d + l + rr
            if deg > 0 then rows[r] = rows[r] + 1; cols[c] = cols[c] + 1 end
            if deg > 2 then bad[(r - 1) * N + c] = true end
        end end
        return rows, cols, bad
    end
    local function checkDone()
        for i = 1, N * N do if uh[i] ~= P.h[i] or uv[i] ~= P.v[i] then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("All aboard! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local rows, _, bad = counts()
        local tot, want = 0, 0
        for k = 1, N do tot = tot + rows[k]; want = want + P.rows[k] end
        local nb = 0
        for _ in pairs(bad) do nb = nb + 1 end
        G.set(string.format("%s · %d of %d track squares%s", LEVELS[level], tot, want, nb > 0 and " · a square with 3+ ends (red)" or ""))
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / (N + 1.4))
        local gw = cell * N
        local ox = math.floor((w - gw) / 2) - math.floor(cell * 0.2)
        local oy = math.floor((h - gw) / 2) + math.floor(cell * 0.3)
        return cell, ox, oy
    end
    local function paint(bb, x, y, w, h)
        if not uh then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xDC, 0xE4, 0xD0))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.rgb(0xF4, 0xF2, 0xE8))
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, K.rgb(0xA0, 0xA8, 0x98))
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, K.rgb(0xA0, 0xA8, 0x98))
        end
        K.border(bb, x + ox - 2, y + oy - 2, cell * N + 4, cell * N + 4, 4, K.rgb(0x40, 0x48, 0x38))
        local rows, cols, bad = counts()
        local function cx(c) return x + ox + math.floor((c - 0.5) * cell) end
        local function cy(r) return y + oy + math.floor((r - 0.5) * cell) end
        local tw = math.max(8, math.floor(cell * 0.16))
        local function seg(x1, y1, x2, y2, col)
            K.line(bb, x1, y1, x2, y2, tw, col)
            K.circle(bb, x1, y1, math.floor(tw / 2), col)
            K.circle(bb, x2, y2, math.floor(tw / 2), col)
        end
        -- entrance and exit
        local ink = done and K.rgb(0x2A, 0x6A, 0x3A) or K.BLACK
        seg(x + ox - math.floor(cell * 0.45), cy(P.A), cx(1), cy(P.A), ink)
        K.drawText(bb, "▶", math.floor(cell * 0.4), x + ox - cell, cy(P.A) - math.floor(cell / 2), math.floor(cell * 0.5), cell, K.C.red, true)
        seg(cx(P.B), cy(N), cx(P.B), y + oy + N * cell + math.floor(cell * 0.4), ink)
        -- track pieces
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            if c < N and uh[i] == 1 then
                local col = (locked(i) or locked(i + 1)) and K.BLACK or (done and ink or K.C.blue)
                if showErr and P.h[i] ~= 1 then col = K.C.orange end
                seg(cx(c), cy(r), cx(c + 1), cy(r), col)
            end
            if r < N and uv[i] == 1 then
                local col = (locked(i) or locked(i + N)) and K.BLACK or (done and ink or K.C.blue)
                if showErr and P.v[i] ~= 1 then col = K.C.orange end
                seg(cx(c), cy(r), cx(c), cy(r + 1), col)
            end
        end end
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            if bad[i] then K.circle(bb, cx(c), cy(r), math.floor(cell * 0.14), K.C.red) end
            if cross[i] then
                local k = math.floor(cell * 0.14)
                local col = (showErr and (P.h[i] == 1 or P.v[i] == 1 or (c > 1 and P.h[i - 1] == 1) or (r > 1 and P.v[i - N] == 1))) and K.C.orange or K.rgb(0x90, 0x90, 0x90)
                K.line(bb, cx(c) - k, cy(r) - k, cx(c) + k, cy(r) + k, 3, col)
                K.line(bb, cx(c) - k, cy(r) + k, cx(c) + k, cy(r) - k, 3, col)
            end
            if P.given[i] then K.border(bb, x + ox + (c - 1) * cell + 4, y + oy + (r - 1) * cell + 4, cell - 8, cell - 8, 2, K.rgb(0x60, 0x60, 0x60), 6) end
        end end
        -- the counts: columns on top, rows on the right
        local fs = math.floor(cell * 0.42)
        local function num(n, have, px, py)
            local col = have == n and K.rgb(0x2A, 0x8A, 0x4A) or (have > n and K.C.red or K.BLACK)
            K.drawText(bb, tostring(n), fs, px, py, cell, cell, col, true)
        end
        for k = 1, N do
            num(P.cols[k], cols[k], x + ox + (k - 1) * cell, y + oy - cell)
            num(P.rows[k], rows[k], x + ox + N * cell + 4, y + oy + (k - 1) * cell)
        end
    end
    local function setEdge(kind, i, val)
        local t = kind == "h" and uh or uv
        if t[i] == val then return end
        undo[#undo + 1] = { kind, i, t[i] }
        t[i] = val
    end
    local function tap(tx, ty)
        if done or not uh then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local fx, fy = (tx - ox) / cell, (ty - oy) / cell
        local c, r = math.floor(fx) + 1, math.floor(fy) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        fx, fy = fx - (c - 1), fy - (r - 1)
        local i = (r - 1) * N + c
        showErr = false
        if math.abs(fx - 0.5) < 0.22 and math.abs(fy - 0.5) < 0.22 then
            if locked(i) then return status("That piece is given") end
            undo[#undo + 1] = { "x", i, cross[i] }
            cross[i] = not cross[i] or nil
            save(); status(); return G.redraw()
        end
        local d = math.min(fx, 1 - fx, fy, 1 - fy)
        local kind, e, other
        if d == fx then if c > 1 then kind, e, other = "h", i - 1, i - 1 end
        elseif d == 1 - fx then if c < N then kind, e, other = "h", i, i + 1 end
        elseif d == fy then if r > 1 then kind, e, other = "v", i - N, i - N end
        else if r < N then kind, e, other = "v", i, i + N end end
        if not kind then return end
        if locked(i) or locked(other) then return status("That piece is given") end
        local t = kind == "h" and uh or uv
        setEdge(kind, e, 1 - t[e])
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or not okn(t.A, 1, t.N) or not okn(t.B, 1, t.N) then return false end
        local n = t.N * t.N
        for _, k in ipairs({ "sh", "sv", "uh", "uv" }) do
            if type(t[k]) ~= "table" then return false end
            for i = 1, n do if t[k][i] ~= 0 and t[k][i] ~= 1 then return false end end
        end
        for _, k in ipairs({ "rows", "cols" }) do
            if type(t[k]) ~= "table" then return false end
            for i = 1, t.N do if not okn(t[k][i], 0, t.N) then return false end end
        end
        if type(t.given) ~= "table" or type(t.cross) ~= "table" then return false end
        for _, g in ipairs(t.given) do
            if type(g) ~= "table" or not okn(g[1], 1, n) or type(g[2]) ~= "table" then return false end
            for s = 1, 4 do if g[2][s] ~= 0 and g[2][s] ~= 1 then return false end end
        end
        for _, i in ipairs(t.cross) do if not okn(i, 1, n) then return false end end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N = saved.N
        P = { N = N, A = saved.A, B = saved.B, rows = saved.rows, cols = saved.cols, given = {}, h = saved.sh, v = saved.sv }
        for _, g in ipairs(saved.given) do P.given[g[1]] = g[2] end
        uh, uv, cross = saved.uh, saved.uv, {}
        for _, i in ipairs(saved.cross) do cross[i] = true end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Train Tracks", color = K.rgb(0x5A, 0x4A, 0x2A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            if u[1] == "x" then cross[u[2]] = u[3] elseif u[1] == "h" then uh[u[2]] = u[3] else uv[u[2]] = u[3] end
            showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do
                if uh[i] == 1 and P.h[i] ~= 1 then wrong = wrong + 1 end
                if uv[i] == 1 and P.v[i] ~= 1 then wrong = wrong + 1 end
            end
            showErr = true
            status(wrong == 0 and "No wrong track so far ✓" or (wrong .. " piece" .. (wrong == 1 and " is" or "s are") .. " wrong (orange)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do
                if uh[i] == 1 and P.h[i] ~= 1 then pick = { "h", i, 0 } break end
                if uv[i] == 1 and P.v[i] ~= 1 then pick = { "v", i, 0 } break end
            end
            if not pick then
                local open = {}
                for i = 1, N * N do
                    if P.h[i] == 1 and uh[i] ~= 1 then open[#open + 1] = { "h", i, 1 } end
                    if P.v[i] == 1 and uv[i] ~= 1 then open[#open + 1] = { "v", i, 1 } end
                end
                if #open > 0 then pick = open[math.random(#open)] end
            end
            if not pick then return end
            setEdge(pick[1], pick[2], pick[3])
            showErr = false
            checkDone(); save(); status(); G.redraw(done)
          end } },
        { { text = "New", callback = fresh },
          { text = "Size…", callback = function()
            local names = {}
            for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and ("  ✓" .. solved[i]) or "") end
            K.choose("Size", names, function(i) level = i; fresh() end)
          end },
          { text = "Clear", callback = function()
            if done then return end
            K.confirm("Clear all your track?", function()
                for i = 1, N * N do
                    if uh[i] ~= 0 then undo[#undo + 1] = { "h", i, uh[i] } uh[i] = 0 end
                    if uv[i] ~= 0 then undo[#undo + 1] = { "v", i, uv[i] } uv[i] = 0 end
                end
                cross = {}
                applyGiven()
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if uh then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
