-- Black Box: find the hidden balls by firing rays into the box and seeing where they come out
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("blackbox")
    local N = 8
    local nballs = st:readSetting("balls") or 4
    local best = st:readSetting("best") or {}
    local wins = st:readSetting("wins") or 0
    local balls, list, marks, pairs_, guess, score, over, verdict
    local G
    local PAIR = { K.C.blue, K.C.green, K.C.purple, K.rgb(0x1E, 0x8A, 0x8A), K.rgb(0x8A, 0x5A, 0x2A), K.rgb(0xC0, 0x3A, 0x8A) }

    local function new()
        balls, list = E.place(N, nballs)
        marks, pairs_, guess, score, over, verdict = {}, 0, {}, 0, false, nil
    end
    local function save()
        st:saveSetting("balls", nballs)
        st:saveSetting("best", best)
        st:saveSetting("wins", wins)
        if over then st:delSetting("game")
        else
            local m = {}
            for k, v in pairs(marks) do m[#m + 1] = { k, v.kind, v.n or 0 } end
            local gl = {}
            for key in pairs(guess) do gl[#gl + 1] = key end
            st:saveSetting("game", { n = nballs, list = list, marks = m, pairs = pairs_, guess = gl, score = score })
        end
        st:flush()
    end
    local function nguess() local n = 0 for _ in pairs(guess) do n = n + 1 end return n end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(verdict) end
        G.set(string.format("%d balls · score %d (lower is better) · %d of %d guessed", nballs, score, nguess(), nballs))
    end
    local function geom(w, h)
        local cell = math.floor((math.min(w, h) - 20) / (N + 2))
        return cell, math.floor((w - cell * (N + 2)) / 2), math.floor((h - cell * (N + 2)) / 2)
    end
    -- the board square (row, col in 0..N+1) of edge point k
    local function portSquare(k)
        if k <= N then return 0, k end
        if k <= 2 * N then return k - N, N + 1 end
        if k <= 3 * N then return N + 1, k - 2 * N end
        return k - 3 * N, 0
    end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE4, 0xE4, 0xE8))
        local bx, by = x + ox + cell, y + oy + cell
        K.fill(bb, bx, by, cell * N, cell * N, K.rgb(0x46, 0x4A, 0x56))
        for r = 1, N do for c = 1, N do
            local cx, cy = bx + (c - 1) * cell, by + (r - 1) * cell
            K.border(bb, cx, cy, cell, cell, 1, K.rgb(0x5E, 0x62, 0x70))
            local key = r * 16 + c
            local mx, my = cx + math.floor(cell / 2), cy + math.floor(cell / 2)
            local rad = math.floor(cell * 0.32)
            if over then
                if balls[key] and guess[key] then K.circle(bb, mx, my, rad, K.C.green)
                elseif balls[key] then K.circle(bb, mx, my, rad, K.C.red); K.circle(bb, mx, my, rad - 7, K.rgb(0x46, 0x4A, 0x56))
                elseif guess[key] then K.circle(bb, mx, my, rad, K.C.orange)
                    K.line(bb, mx - rad, my - rad, mx + rad, my + rad, 6, K.BLACK) end
            elseif guess[key] then
                K.circle(bb, mx, my, rad + 3, K.BLACK)
                K.circle(bb, mx, my, rad, K.C.lyellow)
            end
        end end
        K.border(bb, bx - 3, by - 3, cell * N + 6, cell * N + 6, 4, K.BLACK)
        for k = 1, 4 * N do
            local r, c = portSquare(k)
            local cx, cy = x + ox + c * cell, y + oy + r * cell
            local m = marks[k]
            if m then
                local col = m.kind == "H" and K.C.red or (m.kind == "R" and K.C.orange or PAIR[(m.n - 1) % #PAIR + 1])
                K.rbox(bb, cx + 6, cy + 6, cell - 12, cell - 12, col, false, 0, 12)
                K.drawText(bb, m.kind == "P" and tostring(m.n) or m.kind, math.floor(cell * 0.42), cx + 6, cy + 6, cell - 12, cell - 12, K.WHITE, true)
            else
                K.rbox(bb, cx + 10, cy + 10, cell - 20, cell - 20, K.WHITE, K.rgb(0x70, 0x74, 0x82), 2, 12)
                -- a small arrow into the box
                local mx, my = cx + math.floor(cell / 2), cy + math.floor(cell / 2)
                local _, _, dr, dc = E.port(N, k)
                local hx, hy = mx + dc * 14, my + dr * 14
                K.line(bb, mx - dc * 14, my - dr * 14, hx, hy, 4, K.rgb(0x40, 0x44, 0x50))
                K.line(bb, hx, hy, hx - dc * 10 + dr * 10, hy - dr * 10 + dc * 10, 4, K.rgb(0x40, 0x44, 0x50))
                K.line(bb, hx, hy, hx - dc * 10 - dr * 10, hy - dr * 10 - dc * 10, 4, K.rgb(0x40, 0x44, 0x50))
            end
        end
    end
    local function fire(k)
        if marks[k] then return status("Already fired from there") end
        local out = E.fire(N, balls, k)
        if out == "H" or out == "R" then
            marks[k] = { kind = out }
            score = score + 1
        else
            pairs_ = pairs_ + 1
            marks[k] = { kind = "P", n = pairs_ }
            marks[out] = { kind = "P", n = pairs_ }
            score = score + 2
        end
        save(); status(); G.redraw()
    end
    local function tap(tx, ty)
        if over then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell), math.floor((ty - oy) / cell)
        if r < 0 or r > N + 1 or c < 0 or c > N + 1 then return end
        if r >= 1 and r <= N and c >= 1 and c <= N then
            local key = r * 16 + c
            if guess[key] then guess[key] = nil
            elseif nguess() >= nballs then return status("You've placed all " .. nballs .. " — tap one to move it, or Done ✓")
            else guess[key] = true end
            save(); status(); return G.redraw()
        end
        local k = E.portAt(N, r, c)
        if k then fire(k) end
    end
    local function done()
        if over then return end
        if nguess() ~= nballs then return status("Place all " .. nballs .. " balls first (" .. nguess() .. " so far)") end
        local ok = E.same(N, balls, guess)
        local wrong = 0
        if not ok then for key in pairs(guess) do if not balls[key] then wrong = wrong + 1 end end end
        over = true
        if ok then
            wins = wins + 1
            local key = tostring(nballs)
            local prev = best[key]
            if not prev or score < prev then best[key] = score end
            verdict = string.format("Found them! ★ Score %d%s · New for another", score, (prev and score >= prev) and (" · best " .. prev) or " · new best")
        else
            verdict = string.format("Not quite: %d wrong (real ones ringed red) · score %d", wrong, score + 5 * wrong)
        end
        save(); status(); G.redraw(true)
    end
    local saved = st:readSetting("game")
    if type(saved) == "table" and type(saved.list) == "table" and tonumber(saved.n) then
        nballs, list = saved.n, saved.list
        balls = {}
        for _, p in ipairs(list) do balls[p[1] * 16 + p[2]] = true end
        marks, guess = {}, {}
        for _, m in ipairs(saved.marks or {}) do marks[m[1]] = { kind = m[2], n = m[3] } end
        for _, key in ipairs(saved.guess or {}) do guess[key] = true end
        pairs_, score, over = tonumber(saved.pairs) or 0, tonumber(saved.score) or 0, false
    else
        new()
    end
    G = K.game{ title = "Black Box", color = K.rgb(0x2A, 0x2C, 0x34), square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Done ✓", callback = done },
          { text = "New", callback = function() new(); save(); status(); G.redraw(true) end },
          { text = "Balls…", callback = function()
              local names, vals = {}, { 3, 4, 5, 6 }
              for i, v in ipairs(vals) do names[i] = v .. " balls" .. (best[tostring(v)] and ("  · best " .. best[tostring(v)]) or "") end
              K.choose("How many hidden balls?", names, function(i) nballs = vals[i]; new(); save(); status(); G.redraw(true) end)
          end },
          { text = "Clear", callback = function() if over then return end guess = {}; save(); status(); G.redraw() end } } } }
    status(); G.show()
end
