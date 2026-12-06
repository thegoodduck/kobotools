-- Arrows: put an arrow in every border square so that each number counts the arrows pointing at it
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("arrows")
    local SIZES = { 5, 6, 7 }
    local LEVELS = { "Small 5×5", "Medium 6×6", "Large 7×7" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local P, ring, opts, arrows, undo, done, helped, last, showErr, keyOf
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)

    local function setup()
        ring, opts = E.options(P.N)
        keyOf = {}
        for k, p in ipairs(ring) do keyOf[p[2] * (P.N + 2) + p[1]] = k end
    end
    local function counts()
        return E.numbers(P.N, arrows)
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved%s", LEVELS[level], solved[level], helped and "" or " · no hints ✓")) end
        local n = 0
        for k = 1, #ring do if not arrows[k] then n = n + 1 end end
        G.set(string.format("%s · %d arrows to place · tap a border square", LEVELS[level], n))
    end
    local function checkDone()
        for k = 1, #ring do if not arrows[k] then return end end
        local c = counts()
        for i = 1, P.N * P.N do if c[i] ~= P.clue[i] then return end end
        done = true
        solved[level] = solved[level] + 1
        st:saveSetting("solved", solved); st:flush()
    end
    local function newPuzzle()
        P = E.generate(SIZES[level])
        setup()
        arrows, undo, done, helped, last, showErr = {}, {}, false, false, nil, false
        st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        local n = P.N + 2
        L.cell = math.floor(math.min((w - 20) / n, (h - 20) / n))
        L.gx = math.floor((w - L.cell * n) / 2)
        L.gy = math.floor((h - L.cell * n) / 2)
        return L
    end
    local function paint(bb, x, y, w, h)
        if not P then return end
        local L = geo(w, h)
        local c, N = L.cell, P.N
        K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xE4, 0xDA))
        local ox, oy = x + L.gx, y + L.gy
        -- the squares the last-turned arrow points at
        local lit = {}
        if last and arrows[last] then
            local p = ring[last]
            for _, i in ipairs(E.hits(N, p[1], p[2], arrows[last]) or {}) do lit[i] = true end
        end
        local cnt = counts()
        for yy = 1, N do
            for xx = 1, N do
                local i = (yy - 1) * N + xx
                local px, py = ox + xx * c, oy + yy * c
                local have, want = cnt[i], P.clue[i]
                local bg = K.WHITE
                if lit[i] then bg = K.C.lyellow end
                if have == want then bg = lit[i] and K.C.lyellow or K.C.lgreen end
                if have > want then bg = K.C.lred end
                K.fill(bb, px, py, c, c, bg)
                K.drawText(bb, tostring(want), math.floor(c * 0.5), px, py, c, c, have > want and K.C.red or INK, true)
                if have > 0 and have ~= want then
                    K.drawText(bb, have .. "", math.floor(c * 0.2), px + c - math.floor(c * 0.32), py + 2, math.floor(c * 0.3), math.floor(c * 0.3), K.rgb(0x70, 0x70, 0x70), false)
                end
            end
        end
        for k = 0, N do
            K.fill(bb, ox + c + k * c - 1, oy + c, 2, N * c, K.rgb(0x90, 0x90, 0x90))
            K.fill(bb, ox + c, oy + c + k * c - 1, N * c, 2, K.rgb(0x90, 0x90, 0x90))
        end
        K.border(bb, ox + c - 3, oy + c - 3, N * c + 6, N * c + 6, 4, INK)
        -- the border ring
        for k, p in ipairs(ring) do
            local px, py = ox + p[1] * c, oy + p[2] * c
            local d = arrows[k]
            local wrong = showErr and d and d ~= P.sol[k]
            K.rbox(bb, px + 6, py + 6, c - 12, c - 12, (k == last) and K.C.lblue or K.rgb(0xF6, 0xF4, 0xEE),
                wrong and K.C.red or K.rgb(0xA0, 0xA0, 0xA0), wrong and 5 or 2, 12)
            if d then
                K.drawText(bb, E.ARROW[d], math.floor(c * 0.55), px, py, c, c, wrong and K.C.red or K.C.navy, true)
            else
                K.circle(bb, px + c / 2, py + c / 2, 4, K.rgb(0xA0, 0xA0, 0xA0))
            end
        end
    end
    local function setArrow(k, d)
        undo[#undo + 1] = { k, arrows[k] }
        arrows[k] = d
        last, showErr = k, false
        checkDone()
        status(); G.redraw(done)
    end
    local function tap(tx, ty)
        if not P or done then return end
        local L = geo(G.bw, G.bh)
        local cx, cy = math.floor((tx - L.gx) / L.cell), math.floor((ty - L.gy) / L.cell)
        local k = keyOf[cy * (P.N + 2) + cx]
        if not k then return end
        -- cycle through this square's arrows, then blank
        local o = opts[k]
        local cur = arrows[k]
        local nxt
        if not cur then nxt = o[1].d
        else
            for j, op in ipairs(o) do if op.d == cur then nxt = o[j + 1] and o[j + 1].d or nil end end
        end
        setArrow(k, nxt)
    end

    G = K.game{ title = "Arrows", color = K.rgb(0x1E, 0x3A, 0x8A), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "arrows",
            get = function()
                if not P or done then return nil end
                local a = {}
                for k = 1, #ring do a[k] = arrows[k] or 0 end
                return { level = level, N = P.N, clue = P.clue, sol = P.sol, arrows = a, helped = helped }
            end,
            set = function(t)
                if not SIZES[t.level or 0] or SIZES[t.level] ~= t.N or type(t.clue) ~= "table" or type(t.sol) ~= "table" then return false end
                level = t.level
                P = { N = t.N, clue = t.clue, sol = t.sol }
                setup()
                if #t.sol ~= #ring or #t.clue ~= t.N * t.N then P = nil; return false end
                arrows = {}
                for k = 1, #ring do if (t.arrows or {})[k] and t.arrows[k] > 0 then arrows[k] = t.arrows[k] end end
                undo, done, helped, last, showErr = {}, false, t.helped and true or false, nil, false
            end },
        rows = { {
            { text = "Undo", callback = function()
                if done or not P then return end
                local u = table.remove(undo)
                if not u then return end
                arrows[u[1]] = u[2]; last, showErr = u[1], false
                status(); G.redraw()
            end },
            { text = "Check", callback = function()
                if done or not P then return end
                local wrong = 0
                for k = 1, #ring do if arrows[k] and arrows[k] ~= P.sol[k] then wrong = wrong + 1 end end
                showErr = true
                helped = helped or wrong > 0
                status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " arrow" .. (wrong == 1 and " is" or "s are") .. " wrong (red)"))
                G.redraw()
            end },
            { text = "Hint", callback = function()
                if done or not P then return end
                local pick
                for k = 1, #ring do if arrows[k] and arrows[k] ~= P.sol[k] then pick = k break end end
                if not pick then
                    -- the open square with the fewest choices
                    for k = 1, #ring do if not arrows[k] and (not pick or #opts[k] < #opts[pick]) then pick = k end end
                end
                if not pick then return end
                helped = true
                setArrow(pick, P.sol[pick])
                if not done then status("Hint: that arrow is " .. E.ARROW[P.sol[pick]]) end
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and string.format("  ✓%d", solved[i]) or "") end
                K.choose("New puzzle", names, function(i) level = i; newPuzzle(); status(); G.redraw(true) end)
            end },
        } } }
    if not P then newPuzzle() end
    status()
    G.show()
end
