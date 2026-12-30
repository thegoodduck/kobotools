-- Slant: draw a diagonal in every square so each numbered corner touches that many lines, with no closed loops
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("slant")
    local SIZES = { 5, 6, 8, 10 }
    local LEVELS = { "Easy 5×5", "Medium 6×6", "Hard 8×8", "Expert 10×10" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0, 0 }
    -- damaged settings: a bad size goes back to Easy, bad counts read as 0 (readable ones are kept)
    if not SIZES[level] then level = 1 end
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #LEVELS do if type(solved[i]) ~= "number" or solved[i] < 0 then solved[i] = 0 end end
    local N, clue, sol, cur, undo, done, showErr
    local G

    -- clues are stored as a list of {vertex, number}: settings files keep sparse tables badly
    local function packClues()
        local t = {}
        for v, k in pairs(clue) do t[#t + 1] = { v, k } end
        return t
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game") else st:saveSetting("game", { N = N, clues = packClues(), sol = sol, cur = cur }) end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N) end, function(c, s)
            clue, sol = c, s
            cur, undo, done, showErr = {}, {}, false, false
            for i = 1, N * N do cur[i] = 0 end
            save()
            if after then after() end
        end)
    end
    local function empties()
        local n = 0
        for i = 1, N * N do if cur[i] == 0 then n = n + 1 end end
        return n
    end
    -- per corner: 0 = open, 1 = met (and all its squares filled), 2 = broken
    local function clueState()
        local t = E.touches(N, cur)
        local free = {}
        for v = 1, (N + 1) * (N + 1) do free[v] = 0 end
        for i = 1, N * N do
            if cur[i] == 0 then
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                for dr = 0, 1 do for dc = 0, 1 do local v = E.V(N, r + dr, c + dc); free[v] = free[v] + 1 end end
            end
        end
        local s = {}
        local broken = 0
        for v, k in pairs(clue) do
            if t[v] > k or t[v] + free[v] < k then s[v] = 2; broken = broken + 1
            elseif free[v] == 0 then s[v] = 1
            else s[v] = 0 end
        end
        return s, broken
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local _, broken = clueState()
        local loops = E.loops(N, cur)
        local s = string.format("%s · %d squares left", LEVELS[level], empties())
        if loops then s = s .. " · a loop (red)" elseif broken > 0 then s = s .. " · " .. broken .. " corner" .. (broken == 1 and "" or "s") .. " can't work" end
        G.set(s)
    end
    local function checkDone()
        if empties() > 0 or E.loops(N, cur) then return end
        local _, broken = clueState()
        if broken == 0 then
            done = true
            solved[level] = solved[level] + 1
        end
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 60, h - 60) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xD8, 0xDC, 0xE0))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.rgb(0xF6, 0xF4, 0xEE))
        local grey = K.rgb(0xA8, 0xAC, 0xB0)
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, grey)
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, grey)
        end
        local loops = E.loops(N, cur) or {}
        local thick = math.max(5, math.floor(cell / 11))
        local pad = math.floor(cell * 0.08)
        for i = 1, N * N do
            local v = cur[i]
            if v ~= 0 then
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                local x0, y0 = x + ox + c * cell, y + oy + r * cell
                local col = K.BLACK
                if loops[i] then col = K.C.red
                elseif showErr and v ~= sol[i] then col = K.C.orange
                elseif done then col = K.rgb(0x2A, 0x6A, 0x3A) end
                if v == 1 then K.line(bb, x0 + pad, y0 + pad, x0 + cell - pad, y0 + cell - pad, thick, col)
                else K.line(bb, x0 + cell - pad, y0 + pad, x0 + pad, y0 + cell - pad, thick, col) end
            end
        end
        K.border(bb, x + ox - 2, y + oy - 2, cell * N + 4, cell * N + 4, 4, K.rgb(0x40, 0x44, 0x48))
        local cs = clueState()
        local rad = math.max(16, math.floor(cell * 0.2))
        local fs = math.max(18, math.floor(rad * 1.25))
        for v, k in pairs(clue) do
            local r, c = math.floor((v - 1) / (N + 1)), (v - 1) % (N + 1)
            local px, py = x + ox + c * cell, y + oy + r * cell
            local s = cs[v]
            local fill = s == 1 and K.C.lgreen or (s == 2 and K.rgb(0xF4, 0xB8, 0xB0) or K.WHITE)
            K.circle(bb, px, py, rad + 3, s == 2 and K.C.red or K.BLACK)
            K.circle(bb, px, py, rad, fill)
            K.drawText(bb, tostring(k), fs, px - rad, py - rad, 2 * rad, 2 * rad, K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        undo[#undo + 1] = { i, cur[i] }
        -- empty → \ → / → empty
        cur[i] = (cur[i] + 1) % 3
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.clues) ~= "table" or type(t.cur) ~= "table" or type(t.sol) ~= "table" then return false end
        for i = 1, t.N * t.N do if not okn(t.sol[i], 1, 2) or not okn(t.cur[i], 0, 2) then return false end end
        for _, p in ipairs(t.clues) do if type(p) ~= "table" or not okn(p[1], 1, (t.N + 1) * (t.N + 1)) or not okn(p[2], 0, 4) then return false end end
        return true
    end
    if okSaved(saved) then
        N, sol, cur = saved.N, saved.sol, saved.cur
        clue = {}
        for _, p in ipairs(saved.clues) do clue[p[1]] = p[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Slant", color = K.rgb(0x2E, 0x4A, 0x5A), square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            cur[u[1]] = u[2]; showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do if cur[i] ~= 0 and cur[i] ~= sol[i] then wrong = wrong + 1 end end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " line" .. (wrong == 1 and " is" or "s are") .. " wrong (orange)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do if cur[i] ~= 0 and cur[i] ~= sol[i] then pick = i break end end
            if not pick then
                local empty = {}
                for i = 1, N * N do if cur[i] == 0 then empty[#empty + 1] = i end end
                if #empty > 0 then pick = empty[math.random(#empty)] end
            end
            if not pick then return end
            undo[#undo + 1] = { pick, cur[pick] }
            cur[pick] = sol[pick]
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
            K.confirm("Clear all your lines?", function()
                for i = 1, N * N do if cur[i] ~= 0 then undo[#undo + 1] = { i, cur[i] }; cur[i] = 0 end end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if cur then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
