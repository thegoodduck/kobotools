-- Yajilin: shade squares (never side by side) and draw one loop through all the rest; arrows count shaded squares
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("yajilin")
    local SIZES = { 6, 7, 8 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8" }
    local ARROW = { "↑", "→", "↓", "←" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local N, P, us, uh, uv, undo, done, showErr
    local stepNo = 0 -- one tap can change several things; Undo takes them back together
    local G

    local function zeros() local t = {} for i = 1, N * N do t[i] = 0 end return t end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done or not P then st:delSetting("game")
        else
            local cl = {}
            for i, q in pairs(P.clue) do cl[#cl + 1] = { i, q.d, q.n } end
            st:saveSetting("game", { N = N, clue = cl, shade = P.shade, h = P.h, v = P.v, us = us, uh = uh, uv = uv })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function()
            local p
            for _ = 1, 20 do p = E.generate(N) if p then break end end
            return p
        end, function(p)
            if not p then return K.info("Couldn't make a puzzle, try again") end
            P = p
            us, uh, uv = zeros(), zeros(), zeros()
            undo, done, showErr = {}, false, false
            save()
            if after then after() end
        end)
    end
    local function rc(i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end
    local function deg(i)
        local r, c = rc(i)
        return uh[i] + (c > 1 and uh[i - 1] or 0) + uv[i] + (r > 1 and uv[i - N] or 0)
    end
    local function clueCount(i)
        local n = 0
        for _, j in ipairs(E.ray(N, i, P.clue[i].d)) do if us[j] == 1 then n = n + 1 end end
        return n
    end
    local function badShade(i)
        if us[i] ~= 1 then return false end
        local r, c = rc(i)
        return (c > 1 and us[i - 1] == 1) or (c < N and us[i + 1] == 1) or (r > 1 and us[i - N] == 1) or (r < N and us[i + N] == 1)
    end
    local function checkDone()
        for i = 1, N * N do
            if us[i] ~= P.shade[i] or uh[i] ~= P.h[i] or uv[i] ~= P.v[i] then return end
        end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local open, bad = 0, false
        for i = 1, N * N do
            if not P.clue[i] and us[i] == 0 and deg(i) < 2 then open = open + 1 end
            if badShade(i) or deg(i) > 2 then bad = true end
        end
        G.set(string.format("%s · %d squares to settle%s", LEVELS[level], open, bad and " · something clashes (red)" or ""))
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not us then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE2, 0xE0, 0xDA))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.WHITE)
        local function cx(c) return x + ox + math.floor((c - 0.5) * cell) end
        local function cy(r) return y + oy + math.floor((r - 0.5) * cell) end
        for i = 1, N * N do
            local r, c = rc(i)
            local px, py = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if P.clue[i] then
                K.fill(bb, px, py, cell, cell, K.rgb(0xD0, 0xD0, 0xD0))
                local q = P.clue[i]
                local have = clueCount(i)
                local col = have > q.n and K.C.red or (have == q.n and K.rgb(0x70, 0x70, 0x70) or K.BLACK)
                K.drawText(bb, q.n .. ARROW[q.d], math.floor(cell * 0.4), px, py, cell, cell, col, true)
            elseif us[i] == 1 then
                local col = badShade(i) and K.C.red or ((showErr and P.shade[i] ~= 1) and K.C.orange or K.BLACK)
                K.fill(bb, px + 3, py + 3, cell - 6, cell - 6, col)
            end
        end
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, K.rgb(0x9A, 0x9A, 0x9A))
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, K.rgb(0x9A, 0x9A, 0x9A))
        end
        K.border(bb, x + ox - 2, y + oy - 2, cell * N + 4, cell * N + 4, 4, K.BLACK)
        local tw = math.max(7, math.floor(cell * 0.12))
        local function seg(x1, y1, x2, y2, col)
            K.line(bb, x1, y1, x2, y2, tw, col)
            K.circle(bb, x1, y1, math.floor(tw / 2), col)
            K.circle(bb, x2, y2, math.floor(tw / 2), col)
        end
        for i = 1, N * N do
            local r, c = rc(i)
            local col = done and K.rgb(0x2A, 0x6A, 0x3A) or K.C.blue
            if uh[i] == 1 then seg(cx(c), cy(r), cx(c + 1), cy(r), (showErr and P.h[i] ~= 1) and K.C.orange or col) end
            if uv[i] == 1 then seg(cx(c), cy(r), cx(c), cy(r + 1), (showErr and P.v[i] ~= 1) and K.C.orange or col) end
        end
        for i = 1, N * N do
            if deg(i) > 2 then local r, c = rc(i) K.circle(bb, cx(c), cy(r), math.floor(cell * 0.13), K.C.red) end
        end
    end
    local function change(kind, i, val)
        local t = kind == "s" and us or (kind == "h" and uh or uv)
        if t[i] == val then return end
        undo[#undo + 1] = { kind, i, t[i], stepNo }
        t[i] = val
    end
    local function blocked(i) return P.clue[i] or us[i] == 1 end
    local function tap(tx, ty)
        if done or not us then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local fx, fy = (tx - ox) / cell, (ty - oy) / cell
        local c, r = math.floor(fx) + 1, math.floor(fy) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        fx, fy = fx - (c - 1), fy - (r - 1)
        local i = (r - 1) * N + c
        showErr = false
        stepNo = stepNo + 1
        if math.abs(fx - 0.5) < 0.24 and math.abs(fy - 0.5) < 0.24 then
            if P.clue[i] then return status("Clue squares are never shaded") end
            if us[i] == 0 and deg(i) > 0 then
                -- shading a square lifts the loop through it
                if r > 1 then change("v", i - N, 0) end
                if r < N then change("v", i, 0) end
                if c > 1 then change("h", i - 1, 0) end
                if c < N then change("h", i, 0) end
            end
            change("s", i, 1 - us[i])
        else
            local d = math.min(fx, 1 - fx, fy, 1 - fy)
            local kind, e, other
            if d == fx then if c > 1 then kind, e, other = "h", i - 1, i - 1 end
            elseif d == 1 - fx then if c < N then kind, e, other = "h", i, i + 1 end
            elseif d == fy then if r > 1 then kind, e, other = "v", i - N, i - N end
            else if r < N then kind, e, other = "v", i, i + N end end
            if not kind then return end
            if blocked(i) or blocked(other) then return status("The loop can't enter clue or shaded squares") end
            local t = kind == "h" and uh or uv
            change(kind, e, 1 - t[e])
        end
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.clue) ~= "table" then return false end
        local n = t.N * t.N
        for _, k in ipairs({ "shade", "h", "v", "us", "uh", "uv" }) do
            if type(t[k]) ~= "table" then return false end
            for i = 1, n do if t[k][i] ~= 0 and t[k][i] ~= 1 then return false end end
        end
        for _, q in ipairs(t.clue) do if type(q) ~= "table" or not okn(q[1], 1, n) or not okn(q[2], 1, 4) or not okn(q[3], 0, n) then return false end end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N = saved.N
        P = { N = N, clue = {}, shade = saved.shade, h = saved.h, v = saved.v }
        for _, q in ipairs(saved.clue) do P.clue[q[1]] = { d = q[2], n = q[3] } end
        us, uh, uv = saved.us, saved.uh, saved.uv
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Yajilin", color = K.rgb(0x4A, 0x3A, 0x5A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            if done then return end
            local last = undo[#undo]
            if not last then return end
            while undo[#undo] and undo[#undo][4] == last[4] do
                local u = table.remove(undo)
                local t = u[1] == "s" and us or (u[1] == "h" and uh or uv)
                t[u[2]] = u[3]
            end
            showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do
                if us[i] == 1 and P.shade[i] ~= 1 then wrong = wrong + 1 end
                if uh[i] == 1 and P.h[i] ~= 1 then wrong = wrong + 1 end
                if uv[i] == 1 and P.v[i] ~= 1 then wrong = wrong + 1 end
            end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " mistake" .. (wrong == 1 and "" or "s") .. " (orange)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do
                if us[i] == 1 and P.shade[i] ~= 1 then pick = { "s", i, 0 } break end
                if uh[i] == 1 and P.h[i] ~= 1 then pick = { "h", i, 0 } break end
                if uv[i] == 1 and P.v[i] ~= 1 then pick = { "v", i, 0 } break end
            end
            if not pick then
                local open = {}
                for i = 1, N * N do
                    if P.shade[i] == 1 and us[i] ~= 1 then open[#open + 1] = { "s", i, 1 } end
                    if P.h[i] == 1 and uh[i] ~= 1 then open[#open + 1] = { "h", i, 1 } end
                    if P.v[i] == 1 and uv[i] ~= 1 then open[#open + 1] = { "v", i, 1 } end
                end
                if #open > 0 then pick = open[math.random(#open)] end
            end
            if not pick then return end
            stepNo = stepNo + 1
            change(pick[1], pick[2], pick[3])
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
            K.confirm("Clear the whole grid?", function()
                stepNo = stepNo + 1
                for i = 1, N * N do
                    if us[i] ~= 0 then change("s", i, 0) end
                    if uh[i] ~= 0 then change("h", i, 0) end
                    if uv[i] ~= 0 then change("v", i, 0) end
                end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if us then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
