-- Country Road: one loop that visits every region once; numbers count the loop squares in a region
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    local Y = dofile(here .. "/loop.lua")
    K.seed()
    local st = K.settings("countryroad")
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
    local N, P, ux, uh, uv, undo, done, showErr, numAt
    local stepNo = 0
    local G

    local function zeros() local t = {} for i = 1, N * N do t[i] = 0 end return t end
    local function prep()
        -- where each region's number goes: its first square in reading order
        numAt = {}
        for i = 1, N * N do local k = P.reg[i] if not numAt[k] then numAt[k] = i end end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done or not P then st:delSetting("game")
        else
            local nums = {}
            for k, n in pairs(P.num) do nums[#nums + 1] = { k, n } end
            st:saveSetting("game", { N = N, reg = P.reg, nreg = P.nreg, num = nums, h = P.h, v = P.v, ux = ux, uh = uh, uv = uv })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.busy("Drawing up a " .. N .. "×" .. N .. " map…", function()
            local p
            for _ = 1, 20 do p = E.generate(N, Y.randomLoop) if p then break end end
            return p
        end, function(p)
            if not p then return K.info("Couldn't make a puzzle, try again") end
            P = p
            prep()
            ux, uh, uv = zeros(), zeros(), zeros()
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
    local function regionCounts()
        local t = {}
        for k = 1, P.nreg do t[k] = 0 end
        for i = 1, N * N do if deg(i) > 0 then t[P.reg[i]] = t[P.reg[i]] + 1 end end
        return t
    end
    local function badCross(i)
        -- two squares marked unused, side by side across a border
        if ux[i] ~= 1 then return false end
        local r, c = rc(i)
        for _, j in ipairs({ c > 1 and i - 1, c < N and i + 1, r > 1 and i - N, r < N and i + N }) do
            if j and ux[j] == 1 and P.reg[j] ~= P.reg[i] then return true end
        end
        return false
    end
    local function checkDone()
        for i = 1, N * N do if uh[i] ~= P.h[i] or uv[i] ~= P.v[i] then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Round trip done! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local cnt = regionCounts()
        local visited = 0
        for k = 1, P.nreg do if cnt[k] > 0 then visited = visited + 1 end end
        local bad = false
        for i = 1, N * N do if deg(i) > 2 or badCross(i) then bad = true end end
        G.set(string.format("%s · %d of %d regions visited%s", LEVELS[level], visited, P.nreg, bad and " · something clashes (red)" or ""))
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not ux then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xDE, 0xE6, 0xD6))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.WHITE)
        local function cx(c) return x + ox + math.floor((c - 0.5) * cell) end
        local function cy(r) return y + oy + math.floor((r - 0.5) * cell) end
        -- thin grid, thick region borders
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, K.rgb(0xB8, 0xBC, 0xB4))
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, K.rgb(0xB8, 0xBC, 0xB4))
        end
        for i = 1, N * N do
            local r, c = rc(i)
            if c < N and P.reg[i] ~= P.reg[i + 1] then K.fill(bb, x + ox + c * cell - 3, y + oy + (r - 1) * cell - 2, 6, cell + 4, K.BLACK) end
            if r < N and P.reg[i] ~= P.reg[i + N] then K.fill(bb, x + ox + (c - 1) * cell - 2, y + oy + r * cell - 3, cell + 4, 6, K.BLACK) end
        end
        K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 6, K.BLACK)
        local cnt = regionCounts()
        local fs = math.max(20, math.floor(cell * 0.3))
        for k, i in pairs(numAt) do
            local n = P.num[k]
            if n then
                local r, c = rc(i)
                local col = cnt[k] == n and K.rgb(0x2A, 0x8A, 0x4A) or (cnt[k] > n and K.C.red or K.BLACK)
                K.drawTextL(bb, tostring(n), fs, x + ox + (c - 1) * cell + 8, y + oy + (r - 1) * cell + 4, col, true)
            end
        end
        local tw = math.max(7, math.floor(cell * 0.12))
        local function seg(x1, y1, x2, y2, col)
            K.line(bb, x1, y1, x2, y2, tw, col)
            K.circle(bb, x1, y1, math.floor(tw / 2), col)
            K.circle(bb, x2, y2, math.floor(tw / 2), col)
        end
        local ink = done and K.rgb(0x2A, 0x6A, 0x3A) or K.C.blue
        for i = 1, N * N do
            local r, c = rc(i)
            if uh[i] == 1 then seg(cx(c), cy(r), cx(c + 1), cy(r), (showErr and P.h[i] ~= 1) and K.C.orange or ink) end
            if uv[i] == 1 then seg(cx(c), cy(r), cx(c), cy(r + 1), (showErr and P.v[i] ~= 1) and K.C.orange or ink) end
        end
        for i = 1, N * N do
            local r, c = rc(i)
            if deg(i) > 2 then K.circle(bb, cx(c), cy(r), math.floor(cell * 0.13), K.C.red) end
            if ux[i] == 1 then
                local k = math.floor(cell * 0.13)
                local onLoop = P.h[i] == 1 or P.v[i] == 1 or (c > 1 and P.h[i - 1] == 1) or (r > 1 and P.v[i - N] == 1)
                local col = badCross(i) and K.C.red or ((showErr and onLoop) and K.C.orange or K.rgb(0x88, 0x88, 0x88))
                K.line(bb, cx(c) - k, cy(r) - k, cx(c) + k, cy(r) + k, 3, col)
                K.line(bb, cx(c) - k, cy(r) + k, cx(c) + k, cy(r) - k, 3, col)
            end
        end
    end
    local function change(kind, i, val)
        local t = kind == "x" and ux or (kind == "h" and uh or uv)
        if t[i] == val then return end
        undo[#undo + 1] = { kind, i, t[i], stepNo }
        t[i] = val
    end
    local function tap(tx, ty)
        if done or not ux then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local fx, fy = (tx - ox) / cell, (ty - oy) / cell
        local c, r = math.floor(fx) + 1, math.floor(fy) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        fx, fy = fx - (c - 1), fy - (r - 1)
        local i = (r - 1) * N + c
        showErr = false
        stepNo = stepNo + 1
        if math.abs(fx - 0.5) < 0.24 and math.abs(fy - 0.5) < 0.24 then
            if ux[i] == 0 and deg(i) > 0 then
                if r > 1 then change("v", i - N, 0) end
                if r < N then change("v", i, 0) end
                if c > 1 then change("h", i - 1, 0) end
                if c < N then change("h", i, 0) end
            end
            change("x", i, 1 - ux[i])
        else
            local d = math.min(fx, 1 - fx, fy, 1 - fy)
            local kind, e, other
            if d == fx then if c > 1 then kind, e, other = "h", i - 1, i - 1 end
            elseif d == 1 - fx then if c < N then kind, e, other = "h", i, i + 1 end
            elseif d == fy then if r > 1 then kind, e, other = "v", i - N, i - N end
            else if r < N then kind, e, other = "v", i, i + N end end
            if not kind then return end
            local t = kind == "h" and uh or uv
            if t[e] == 0 then change("x", i, 0); change("x", other, 0) end
            change(kind, e, 1 - t[e])
        end
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or not okn(t.nreg, 1, t.N * t.N) then return false end
        local n = t.N * t.N
        for _, k in ipairs({ "h", "v", "ux", "uh", "uv" }) do
            if type(t[k]) ~= "table" then return false end
            for i = 1, n do if t[k][i] ~= 0 and t[k][i] ~= 1 then return false end end
        end
        if type(t.reg) ~= "table" then return false end
        for i = 1, n do if not okn(t.reg[i], 1, t.nreg) then return false end end
        if type(t.num) ~= "table" then return false end
        for _, q in ipairs(t.num) do if type(q) ~= "table" or not okn(q[1], 1, t.nreg) or not okn(q[2], 0, n) then return false end end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N = saved.N
        P = { N = N, reg = saved.reg, nreg = saved.nreg, num = {}, h = saved.h, v = saved.v }
        for _, q in ipairs(saved.num) do P.num[q[1]] = q[2] end
        prep()
        ux, uh, uv = saved.ux, saved.uh, saved.uv
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Country Road", color = K.rgb(0x3A, 0x5A, 0x3A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            if done then return end
            local last = undo[#undo]
            if not last then return end
            while undo[#undo] and undo[#undo][4] == last[4] do
                local u = table.remove(undo)
                local t = u[1] == "x" and ux or (u[1] == "h" and uh or uv)
                t[u[2]] = u[3]
            end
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
            status(wrong == 0 and "No wrong road so far ✓" or (wrong .. " piece" .. (wrong == 1 and " is" or "s are") .. " wrong (orange)"))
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
            K.confirm("Clear the whole map?", function()
                stepNo = stepNo + 1
                for i = 1, N * N do
                    if ux[i] ~= 0 then change("x", i, 0) end
                    if uh[i] ~= 0 then change("h", i, 0) end
                    if uv[i] ~= 0 then change("v", i, 0) end
                end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if ux then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
