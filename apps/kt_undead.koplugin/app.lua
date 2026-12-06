-- Undead: place ghosts, vampires and zombies among the mirrors so each edge number counts the monsters seen
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("undead")
    local SIZES = { 4, 5, 6 }
    local LEVELS = { "Easy 4×4", "Medium 5×5", "Hard 6×6" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local N, P, cur, undo, done, showErr, paths, starts, brush
    local G
    local SYM = { "G", "V", "Z" }
    local NAMES = { "Ghost", "Vampire", "Zombie" }
    local MCOL = { K.rgb(0x6A, 0x8A, 0xC8), K.C.red, K.C.green }

    local function prep()
        paths, starts = E.paths(N, P.grid)
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game") else st:saveSetting("game", { N = N, P = P, cur = cur }) end
        st:flush()
    end
    local function newPuzzle()
        N = SIZES[level]
        local p
        repeat p = E.generate(N) until p
        P = p
        cur, undo, done, showErr = {}, {}, false, false
        prep()
    end
    -- a clue: 2 = broken, 1 = exactly met with its line full, 0 = open
    local function clueState(k)
        local seen, open = 0, 0
        for _, q in ipairs(paths[k]) do
            local m = cur[q[1]]
            if not m then open = open + 1 elseif E.sees(m, q[2]) then seen = seen + 1 end
        end
        if seen > P.clue[k] or seen + open < P.clue[k] then return 2 end
        if open == 0 and seen == P.clue[k] then return 1 end
        return 0
    end
    local function placed()
        local n = { 0, 0, 0 }
        for _, m in pairs(cur) do n[m] = n[m] + 1 end
        return n
    end
    local function checkDone()
        for i = 1, N * N do if P.grid[i] == "." and not cur[i] then return end end
        local n = placed()
        for m = 1, 3 do if n[m] ~= P.counts[m] then return end end
        for k = 1, #paths do if clueState(k) ~= 1 then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        G.set(string.format("%s · placing %s · tap a square", LEVELS[level], NAMES[brush] or "—"))
    end
    local function geom(w, h)
        local top = 150
        local cell = math.floor(math.min((w - 40) / (N + 2), (h - top - 20) / (N + 2)))
        local ox = math.floor((w - cell * (N + 2)) / 2) + cell
        return cell, ox, top + cell
    end
    -- where clue k sits (outside the grid)
    local function cluePos(k, cell, ox, oy)
        local s0 = starts[k]
        return ox + (s0[2] - 1) * cell, oy + (s0[1] - 1) * cell
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xEE, 0xEC, 0xF2))
        local cell, ox, oy = geom(w, h)
        -- the monster palette with counts still to place
        local n = placed()
        local pw = math.floor((w - 80) / 3)
        for m = 1, 3 do
            local px = x + 20 + (m - 1) * (pw + 20)
            local on = brush == m
            K.rbox(bb, px, y + 14, pw, 110, on and K.C.lyellow or K.WHITE, on and K.C.orange or K.BLACK, on and 5 or 2, 14)
            K.circle(bb, px + 60, y + 69, 38, MCOL[m])
            K.drawText(bb, SYM[m], 40, px + 22, y + 31, 76, 76, K.WHITE, true)
            K.drawTextL(bb, NAMES[m], 26, px + 112, y + 34, K.BLACK, true)
            local left = P.counts[m] - n[m]
            K.drawTextL(bb, n[m] .. " of " .. P.counts[m], 24, px + 112, y + 72, left < 0 and K.C.red or (left == 0 and K.C.green or K.DARK))
        end
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            K.fill(bb, cx, cy, cell, cell, K.WHITE)
            K.border(bb, cx, cy, cell, cell, 2, K.rgb(0x8A, 0x8A, 0x9A))
            local g = P.grid[i]
            if g == "/" then K.line(bb, cx + 8, cy + cell - 8, cx + cell - 8, cy + 8, 7, K.rgb(0x40, 0x40, 0x50))
            elseif g == "\\" then K.line(bb, cx + 8, cy + 8, cx + cell - 8, cy + cell - 8, 7, K.rgb(0x40, 0x40, 0x50))
            elseif cur[i] then
                local m = cur[i]
                local wrong = showErr and P.mon[i] ~= m
                K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.36), wrong and K.BLACK or MCOL[m])
                K.drawText(bb, SYM[m], math.floor(cell * 0.4), cx, cy, cell, cell, wrong and K.C.red or K.WHITE, true)
            end
        end end
        K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 4, K.BLACK)
        for k = 1, #paths do
            local px, py = cluePos(k, cell, x + ox, y + oy)
            local s = done and 1 or clueState(k)
            K.drawText(bb, tostring(P.clue[k]), math.floor(cell * 0.42), px, py, cell, cell, s == 2 and K.C.red or (s == 1 and K.C.green or K.BLACK), true)
        end
    end
    local function tap(tx, ty)
        if done then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        if ty < 130 then
            local pw = math.floor((G.bw - 80) / 3)
            local m = math.floor((tx - 20) / (pw + 20)) + 1
            if m >= 1 and m <= 3 then brush = m; status(); return G.redraw() end
            return
        end
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        if P.grid[i] ~= "." then return end
        undo[#undo + 1] = { i, cur[i] }
        -- tap with the picked monster; tap the same one again to clear it
        if cur[i] == brush then cur[i] = nil else cur[i] = brush end
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local saved = st:readSetting("game")
    if type(saved) == "table" and saved.N == SIZES[level] and type(saved.P) == "table" and type(saved.cur) == "table" then
        N, P, cur = saved.N, saved.P, {}
        for k, v in pairs(saved.cur) do cur[tonumber(k)] = v end
        undo, done, showErr = {}, false, false
        prep()
    else newPuzzle() end
    brush = 1
    local function fresh() newPuzzle(); save(); status(); G.redraw(true) end
    G = K.game{ title = "Undead", color = K.rgb(0x4A, 0x3A, 0x5A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
              local u = table.remove(undo)
              if not u or done then return end
              cur[u[1]] = u[2]; showErr = false
              save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
              if done then return end
              local wrong = 0
              for i, m in pairs(cur) do if P.mon[i] ~= m then wrong = wrong + 1 end end
              showErr = true
              status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " monster" .. (wrong == 1 and " is" or "s are") .. " wrong (black)"))
              G.redraw()
          end },
          { text = "Hint", callback = function()
              if done then return end
              local pick
              for i, m in pairs(cur) do if P.mon[i] ~= m then pick = i break end end
              if not pick then
                  local open = {}
                  for i = 1, N * N do if P.grid[i] == "." and not cur[i] then open[#open + 1] = i end end
                  if #open == 0 then return end
                  pick = open[math.random(#open)]
              end
              undo[#undo + 1] = { pick, cur[pick] }
              cur[pick] = P.mon[pick]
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
              K.confirm("Clear all your monsters?", function()
                  for i, m in pairs(cur) do undo[#undo + 1] = { i, m } end
                  cur = {}; showErr = false; save(); status(); G.redraw(true)
              end)
          end } } } }
    status(); G.show()
end
