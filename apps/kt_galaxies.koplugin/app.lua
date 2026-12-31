-- Galaxies: split the grid into regions that each have a dot at their centre and look the same turned upside down
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("galaxies")
    local SIZES = { 6, 7, 8, 9 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8", "Expert 9×9" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local mirrorOn = st:readSetting("mirror")
    if type(mirrorOn) ~= "boolean" then mirrorOn = true end
    local N, P, own, cur, done, undo, colour
    local G, build

    -- colours for the dots: neighbouring galaxies (in the answer) never share one
    local function paintColours()
        colour = {}
        local adj = {}
        for d = 1, #P.dots do adj[d] = {} end
        for i = 1, N * N do
            for _, k in ipairs(E.nbrs(N, i)) do
                local a, b = P.sol[i], P.sol[k]
                if a ~= b then adj[a][b] = true; adj[b][a] = true end
            end
        end
        for d = 1, #P.dots do
            local used = {}
            for e in pairs(adj[d]) do if colour[e] then used[colour[e]] = true end end
            local start = math.random(#K.SEQ)
            for k = 0, #K.SEQ - 1 do
                local c = (start + k - 1) % #K.SEQ + 1
                if not used[c] then colour[d] = c break end
            end
            colour[d] = colour[d] or 1
        end
    end
    local function newPuzzle()
        N = SIZES[level]
        local p
        for _ = 1, 5 do p = E.generate(N, 3, N <= 7 and 12 or 16) if p then break end end
        P = p
        own, undo = {}, {}
        -- the squares touching a dot are already its own
        for d, dot in ipairs(P.dots) do for _, i in ipairs(E.core(N, dot)) do own[i] = d end end
        cur, done = nil, false
        paintColours()
    end
    local function isCore(i) for _, j in ipairs(E.core(N, P.dots[own[i] or 0] or { -9, -9 })) do if j == i then return true end end return false end
    local function rc(i) return math.floor((i - 1) / N), (i - 1) % N end

    -- a galaxy is wrong when one of its squares has no partner across the dot, or it is in pieces
    local bad
    local function analyse()
        bad = {}
        for d = 1, #P.dots do
            local cells = {}
            for i = 1, N * N do if own[i] == d then cells[#cells + 1] = i end end
            local wrong = false
            for _, i in ipairs(cells) do local m = E.mi(N, P.dots[d], i) if not m or own[m] ~= d then wrong = true break end end
            if not wrong and #cells > 0 then
                local seen, stack, n = { [cells[1]] = true }, { cells[1] }, 0
                while #stack > 0 do
                    local j = table.remove(stack)
                    n = n + 1
                    for _, k in ipairs(E.nbrs(N, j)) do if own[k] == d and not seen[k] then seen[k] = true; stack[#stack + 1] = k end end
                end
                if n ~= #cells then wrong = true end
            end
            bad[d] = wrong
        end
    end
    local function checkSolved()
        for i = 1, N * N do if not own[i] then return false end end
        for d = 1, #P.dots do if bad[d] then return false end end
        return true
    end
    local function counts()
        local f = 0
        for i = 1, N * N do if own[i] then f = f + 1 end end
        return f, N * N
    end
    local function status(msg)
        if msg then G.set(msg) return end
        if done then G.set("Solved! ★  New puzzle for another") return end
        local f, n = counts()
        if not cur then G.set(string.format("%s · %d/%d · tap a dot to pick it", LEVELS[level], f, n)) return end
        G.set(string.format("%s · %d/%d · tap squares to add or remove", LEVELS[level], f, n))
    end

    local function geom(w, h)
        local cell = math.floor(math.min(w - 30, h - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local light = {}
    local function tint(c) if not light[c] then light[c] = K.lighten(K.SEQ[c], 0.62) end return light[c] end
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x0, y0, w, h, K.WHITE)
        for i = 1, N * N do
            local r, c = rc(i)
            local cx, cy = x0 + ox + c * cell, y0 + oy + r * cell
            local d = own[i]
            local bg = K.rgb(0xFB, 0xF9, 0xF4)
            if d then bg = done and tint(colour[d]) or (bad[d] and K.rgb(0xE8, 0xE8, 0xE8) or tint(colour[d])) end
            K.fill(bb, cx, cy, cell, cell, bg)
            if d and bad[d] and not done then
                -- hatched: this galaxy isn't right yet
                for k = 4, cell - 10, 16 do K.fill(bb, cx + k, cy + cell - 10, 8, 4, K.DARK); K.fill(bb, cx + k, cy + 6, 8, 4, K.DARK) end
            end
        end
        -- grid, then walls between different galaxies
        local gl = K.rgb(0xC4, 0xC4, 0xC4)
        for k = 1, N - 1 do
            K.fill(bb, x0 + ox + k * cell - 1, y0 + oy, 2, N * cell, gl)
            K.fill(bb, x0 + ox, y0 + oy + k * cell - 1, N * cell, 2, gl)
        end
        for i = 1, N * N do
            local r, c = rc(i)
            local cx, cy = x0 + ox + c * cell, y0 + oy + r * cell
            if c < N - 1 and own[i] ~= own[i + 1] and (own[i] or own[i + 1]) then K.fill(bb, cx + cell - 2, cy - 2, 5, cell + 4, K.BLACK) end
            if r < N - 1 and own[i] ~= own[i + N] and (own[i] or own[i + N]) then K.fill(bb, cx - 2, cy + cell - 2, cell + 4, 5, K.BLACK) end
        end
        K.border(bb, x0 + ox - 3, y0 + oy - 3, N * cell + 6, N * cell + 6, 6, K.BLACK)
        -- the dots
        local rad = math.max(9, math.floor(cell * 0.17))
        for d, dot in ipairs(P.dots) do
            local px, py = x0 + ox + math.floor(dot[2] * cell / 2), y0 + oy + math.floor(dot[1] * cell / 2)
            if d == cur and not done then
                K.circle(bb, px, py, rad + 9, K.BLACK)
                K.circle(bb, px, py, rad + 5, K.SEQ[colour[d]])
            else
                K.circle(bb, px, py, rad + 3, K.BLACK)
                K.circle(bb, px, py, rad, K.WHITE)
            end
        end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        st:saveSetting("mirror", mirrorOn)
        if done then st:delSetting("game")
        else
            local dots, o = {}, {}
            for d, dot in ipairs(P.dots) do dots[d] = { dot[1], dot[2] } end
            for i = 1, N * N do o[i] = own[i] or 0 end
            st:saveSetting("game", { N = N, dots = dots, sol = P.sol, own = o, level = level })
        end
        st:flush()
    end
    -- a tap near a dot picks the dot; otherwise the square under it
    local function hit(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        local best, bd = nil, (cell * 0.3) ^ 2
        for d, dot in ipairs(P.dots) do
            local dx, dy = tx - (ox + dot[2] * cell / 2), ty - (oy + dot[1] * cell / 2)
            local q = dx * dx + dy * dy
            if q < bd then best, bd = d, q end
        end
        if best then return "dot", best end
        local c, r = math.floor((tx - ox) / cell), math.floor((ty - oy) / cell)
        if r >= 0 and r < N and c >= 0 and c < N then return "cell", r * N + c + 1 end
    end
    local function after()
        analyse()
        if checkSolved() then done = true; cur = nil; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    -- give square i to galaxy d (nil clears it), with its mirror when that helper is on
    local function assign(i, d)
        local step = {}
        local function one(j, v)
            if isCore(j) then return end
            step[#step + 1] = { j, own[j] }
            own[j] = v
        end
        local was = own[i]
        one(i, d)
        if mirrorOn then
            if d then
                local m = E.mi(N, P.dots[d], i)
                if m and m ~= i then one(m, d) end
            elseif was then
                local m = E.mi(N, P.dots[was], i)
                if m and m ~= i and own[m] == was then one(m, nil) end
            end
        end
        if #step > 0 then undo[#undo + 1] = step; if #undo > 300 then table.remove(undo, 1) end end
    end

    local function okSaved(t)
        if type(t) ~= "table" or t.level ~= level or t.N ~= SIZES[level] then return false end
        if type(t.dots) ~= "table" or type(t.sol) ~= "table" or type(t.own) ~= "table" or #t.dots < 1 then return false end
        local n, nd = t.N * t.N, #t.dots
        for _, d in ipairs(t.dots) do if type(d) ~= "table" or not okn(d[1], 1, 2 * t.N) or not okn(d[2], 1, 2 * t.N) then return false end end
        for i = 1, n do if not okn(t.sol[i], 1, nd) or not okn(t.own[i], 0, nd) then return false end end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N = saved.N
        P = { N = N, dots = saved.dots, sol = saved.sol }
        own, undo = {}, {}
        for i = 1, N * N do local v = saved.own and saved.own[i] or 0 if v > 0 then own[i] = v end end
        for d, dot in ipairs(P.dots) do for _, i in ipairs(E.core(N, dot)) do own[i] = d end end
        cur, done = nil, false
        paintColours()
    else
        newPuzzle()
    end
    analyse()

    local function fresh()
        local oldN = N
        newPuzzle()
        analyse()
        save()
        if N ~= oldN then
            local old = G
            build()
            UIManager:close(old.root)
        else
            status(); G.redraw(true)
        end
    end
    build = function()
        G = K.game{ title = "Galaxies", color = K.rgb(0x2A, 0x24, 0x5A), square = true, paint = paint, on_close = on_close,
            tap = function(tx, ty)
                if done then return end
                local kind, v = hit(tx, ty)
                if kind == "dot" then
                    if cur == v then cur = nil else cur = v end
                    status(); return G.redraw()
                end
                if kind ~= "cell" then return end
                local i = v
                if isCore(i) then cur = own[i]; status(); return G.redraw() end
                if not cur then
                    -- tapping a square of a galaxy picks that galaxy
                    if own[i] then cur = own[i]; status(); return G.redraw() end
                    return status("Tap a dot first, then the squares that belong to it")
                end
                if own[i] == cur then assign(i, nil) else assign(i, cur) end
                after()
            end,
            hold = function(tx, ty)
                if done then return end
                local kind, i = hit(tx, ty)
                if kind == "cell" and own[i] and not isCore(i) then assign(i, nil); after() end
            end,
            rows = {
            { { text = mirrorOn and "Mirror ✓" or "Mirror", callback = function()
                mirrorOn = not mirrorOn
                G.buttons[1][1]:setText(mirrorOn and "Mirror ✓" or "Mirror", G.buttons[1][1].width)
                save(); status(); G.redraw()
              end },
              { text = "Undo", callback = function()
                local step = table.remove(undo)
                if not step or done then return end
                for k = #step, 1, -1 do own[step[k][1]] = step[k][2] end
                after()
              end },
              { text = "Hint", callback = function()
                if done then return end
                for i = 1, N * N do
                    if own[i] and own[i] ~= P.sol[i] then
                        local step = { { i, own[i] } }
                        own[i] = nil
                        undo[#undo + 1] = step
                        analyse(); save(); G.redraw()
                        return status("That square was in the wrong galaxy: cleared")
                    end
                end
                local pick
                for i = 1, N * N do
                    if not own[i] then
                        for _, k in ipairs(E.nbrs(N, i)) do if own[k] == P.sol[i] then pick = i break end end
                        if pick then break end
                    end
                end
                if not pick then for i = 1, N * N do if not own[i] then pick = i break end end end
                if not pick then return end
                local d = P.sol[pick]
                local was = mirrorOn
                mirrorOn = true
                assign(pick, d)
                mirrorOn = was
                cur = d
                after()
              end } },
            { { text = "Clear", callback = function()
                K.confirm("Clear the whole grid?", function()
                    for i = 1, N * N do if not isCore(i) then own[i] = nil end end
                    undo = {}; cur = nil
                    after()
                end)
              end },
              { text = "New", callback = function() fresh() end },
              { text = "Size…", callback = function() K.choose("Puzzle", LEVELS, function(i) level = i; fresh() end) end } } } }
        status(); G.show()
    end
    build()
end
