-- Heyawake: shade squares so each numbered room holds that many, shaded squares never touch,
-- white squares stay joined, and no straight white line runs through more than two rooms
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("heyawake")
    local SIZES = { 6, 7, 8, 9 }
    local DROP = { 0.35, 0.6, 1, 1 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8", "Expert 9×9" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0, 0 }
    -- damaged settings: a bad size goes back to Easy, bad counts read as 0 (readable ones are kept)
    if not SIZES[level] then level = 1 end
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #LEVELS do if type(solved[i]) ~= "number" or solved[i] < 0 then solved[i] = 0 end end
    -- cur: 0 empty, 1 shaded, 2 dot
    local N, room, nrooms, clue, sol, cur, undo, done, showErr
    local G
    local INK = K.rgb(0x3A, 0x2E, 0x4E)

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            -- clue per room as a list of {room, number}: sparse tables don't survive settings files
            local cl = {}
            for k = 1, nrooms do if clue[k] then cl[#cl + 1] = { k, clue[k] } end end
            st:saveSetting("game", { N = N, room = room, nrooms = nrooms, clues = cl, sol = sol, cur = cur })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.busy("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N, DROP[level]) end, function(rm, rects, cl, s)
            if not rm then return K.info("Couldn't make a puzzle, try again.") end
            room, nrooms, clue, sol = rm, #rects, cl, s
            cur, undo, done, showErr = {}, {}, false, false
            for i = 1, N * N do cur[i] = 0 end
            save()
            if after then after() end
        end)
    end
    local function grid(loose)
        local g = {}
        for i = 1, N * N do g[i] = cur[i] == 1 and 1 or 0 end
        return g
    end
    local function roomCounts()
        local have, open = {}, {}
        for k = 1, nrooms do have[k] = 0; open[k] = 0 end
        for i = 1, N * N do
            if cur[i] == 1 then have[room[i]] = have[room[i]] + 1 elseif cur[i] == 0 then open[room[i]] = open[room[i]] + 1 end
        end
        return have, open
    end
    local function empties()
        local n = 0
        for i = 1, N * N do if cur[i] == 0 then n = n + 1 end end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local g = grid()
        local s = LEVELS[level] .. " · " .. empties() .. " blank"
        if #E.touching(N, g) > 0 then s = s .. " · shaded squares touch"
        elseif #E.longRuns(N, room, g) > 0 and empties() == 0 then s = s .. " · a white line crosses 3 rooms"
        elseif not E.whiteGroup(N, g) then s = s .. " · white is cut apart" end
        G.set(s)
    end
    local function checkDone()
        for i = 1, N * N do if (cur[i] == 1) ~= (sol[i] == 1) then return end end
        done = true
        solved[level] = solved[level] + 1
        for i = 1, N * N do if cur[i] == 0 then cur[i] = 2 end end
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xDE, 0xDA, 0xE4))
        local g = grid()
        local have, open = roomCounts()
        -- long white lines (only those fully decided: both ends shaded or at the edge) in light red
        local hot = {}
        for _, run in ipairs(E.longRuns(N, room, (function()
            local t = {}
            for i = 1, N * N do t[i] = cur[i] == 2 and 0 or 1 end
            return t
        end)())) do for _, i in ipairs(run) do hot[i] = true end end
        local touch = {}
        for _, p in ipairs(E.touching(N, g)) do touch[p[1]] = true; touch[p[2]] = true end
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local v = cur[i]
            if v == 1 then
                local wrong = (showErr and sol[i] ~= 1) or touch[i]
                K.fill(bb, cx, cy, cell, cell, done and K.rgb(0x2A, 0x6A, 0x3A) or (wrong and K.C.red or INK))
            else
                K.fill(bb, cx, cy, cell, cell, hot[i] and K.rgb(0xF8, 0xD4, 0xCC) or K.rgb(0xF8, 0xF6, 0xF0))
                if v == 2 then
                    local wrong = showErr and sol[i] == 1
                    K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.max(5, math.floor(cell / 10)), wrong and K.C.red or K.rgb(0x80, 0x84, 0x90))
                end
            end
            K.border(bb, cx, cy, cell, cell, 1, K.rgb(0xB0, 0xAC, 0xB8))
        end end
        -- room walls
        local wall = math.max(4, math.floor(cell / 16))
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if c < N and room[i + 1] ~= room[i] then K.fill(bb, cx + cell - math.floor(wall / 2), cy - math.floor(wall / 2), wall, cell + wall, K.BLACK) end
            if r < N and room[i + N] ~= room[i] then K.fill(bb, cx - math.floor(wall / 2), cy + cell - math.floor(wall / 2), cell + wall, wall, K.BLACK) end
        end end
        -- numbers in the top-left square of each room
        local shown = {}
        local fs = math.floor(cell * 0.42)
        for i = 1, N * N do
            local k = room[i]
            if clue[k] and not shown[k] then
                shown[k] = true
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                local cx, cy = x + ox + c * cell, y + oy + r * cell
                local col = K.BLACK
                if have[k] > clue[k] or have[k] + open[k] < clue[k] then col = K.C.red
                elseif open[k] == 0 or have[k] == clue[k] then col = K.rgb(0x2A, 0x8A, 0x3A) end
                local bx, bs = cx + 6, math.floor(cell * 0.5)
                if cur[i] == 1 then K.rbox(bb, bx, cy + 6, bs, bs, K.WHITE, false, 0, 8) end
                K.drawText(bb, tostring(clue[k]), fs, bx, cy + 6, bs, bs, col, true)
            end
        end
        K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 5, K.BLACK)
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        undo[#undo + 1] = { i, cur[i] }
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
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.room) ~= "table" or type(t.clues) ~= "table" then return false end
        if type(t.cur) ~= "table" or type(t.sol) ~= "table" or not okn(t.nrooms, 1, t.N * t.N) then return false end
        for i = 1, t.N * t.N do
            if not okn(t.room[i], 1, t.nrooms) or not okn(t.sol[i], 0, 1) or not okn(t.cur[i], 0, 2) then return false end
        end
        for _, p in ipairs(t.clues) do if type(p) ~= "table" or not okn(p[1], 1, t.nrooms) or not okn(p[2], 0, t.N * t.N) then return false end end
        return true
    end
    if okSaved(saved) then
        N, room, nrooms, sol, cur = saved.N, saved.room, saved.nrooms, saved.sol, saved.cur
        clue = {}
        for _, p in ipairs(saved.clues) do clue[p[1]] = p[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Heyawake", color = INK, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            cur[u[1]] = u[2]; showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do if (cur[i] == 1 and sol[i] ~= 1) or (cur[i] == 2 and sol[i] == 1) then wrong = wrong + 1 end end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (red)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do if (cur[i] == 1 and sol[i] ~= 1) or (cur[i] == 2 and sol[i] == 1) then pick = i break end end
            if not pick then
                local want, any = {}, {}
                for i = 1, N * N do if cur[i] == 0 then any[#any + 1] = i; if sol[i] == 1 then want[#want + 1] = i end end end
                local from = #want > 0 and want or any
                if #from > 0 then pick = from[math.random(#from)] end
            end
            if not pick then return end
            undo[#undo + 1] = { pick, cur[pick] }
            cur[pick] = sol[pick] == 1 and 1 or 2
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
            K.confirm("Clear all your squares?", function()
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
