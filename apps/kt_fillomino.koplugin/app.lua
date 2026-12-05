-- Fillomino: split the grid into regions; a region of n squares holds the number n, and equal regions never touch
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("fillomino")
    local SIZES = { 6, 7, 8, 9 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8", "Expert 9×9" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0, 0 }
    local N, P, val, sel, brush, done, undo
    local G, build
    -- pale fills for finished regions, by size
    local TINT = {
        K.rgb(0xF2, 0xE6, 0xD8), K.rgb(0xDC, 0xEC, 0xF8), K.rgb(0xE2, 0xF2, 0xDC), K.rgb(0xFA, 0xEA, 0xC8), K.rgb(0xEC, 0xE0, 0xF4),
        K.rgb(0xD8, 0xF0, 0xEC), K.rgb(0xF8, 0xDE, 0xE0), K.rgb(0xE8, 0xE8, 0xD0), K.rgb(0xDE, 0xE4, 0xF0),
    }

    local function newPuzzle()
        N = SIZES[level]
        local p
        for _ = 1, 5 do p = E.generate(N, 3, 5) if p then break end end
        P = p
        val, undo = {}, {}
        for i = 1, N * N do val[i] = P.giv[i] or 0 end
        sel, brush, done = nil, nil, false
    end
    local function rc(i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end

    -- every region: size, whether it can still grow; state[i] = "ok" | "short" | "over" | "stuck"
    local state
    local function analyse()
        state = {}
        local mark = {}
        for i = 1, N * N do
            if val[i] > 0 and not mark[i] then
                local cells, open = { i }, false
                mark[i] = true
                local k = 1
                while k <= #cells do
                    local j = cells[k]
                    for _, q in ipairs(E.nbrs(N, j)) do
                        if val[q] == 0 then open = true
                        elseif val[q] == val[i] and not mark[q] then mark[q] = true; cells[#cells + 1] = q end
                    end
                    k = k + 1
                end
                local s = #cells == val[i] and "ok" or (#cells > val[i] and "over" or (open and "short" or "stuck"))
                for _, j in ipairs(cells) do state[j] = s end
            end
        end
    end
    local function checkSolved()
        for i = 1, N * N do if val[i] == 0 or state[i] ~= "ok" then return false end end
        return true
    end
    local function counts()
        local f = 0
        for i = 1, N * N do if val[i] > 0 then f = f + 1 end end
        return f, N * N
    end
    local function status(msg)
        if msg then G.set(msg) return end
        if done then G.set("Solved! ★  New puzzle for another") return end
        if brush then G.set(string.format("Painting %d: tap squares · tap %d again to stop", brush, brush)) return end
        local f, n = counts()
        G.set(string.format("%s · %d/%d · solved %d", LEVELS[level], f, n, solved[level]))
    end

    local function geom(w, h)
        local cell = math.floor(math.min(w - 30, h - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x0, y0, w, h, K.WHITE)
        for i = 1, N * N do
            local r, c = rc(i)
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            local v = val[i]
            local bg
            if done then bg = K.C.lgreen
            elseif i == sel then bg = K.C.lyellow
            elseif v > 0 and state[i] == "ok" then bg = TINT[v] or K.WHITE
            else bg = K.rgb(0xFB, 0xF9, 0xF4) end
            K.fill(bb, cx, cy, cell, cell, bg)
            if v > 0 then
                local given = P.giv[i] ~= nil
                local bad = state[i] == "over" or state[i] == "stuck"
                K.drawText(bb, tostring(v), math.floor(cell * 0.52), cx, cy, cell, cell, given and K.BLACK or (bad and K.C.red or K.C.blue), given)
            end
        end
        -- thin grid, then thick walls between squares that can't be in the same region
        local gl = K.rgb(0xB8, 0xB8, 0xB8)
        for k = 1, N - 1 do
            K.fill(bb, x0 + ox + k * cell - 1, y0 + oy, 2, N * cell, gl)
            K.fill(bb, x0 + ox, y0 + oy + k * cell - 1, N * cell, 2, gl)
        end
        for i = 1, N * N do
            local r, c = rc(i)
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            local v = val[i]
            if v > 0 then
                if c < N and val[i + 1] > 0 and val[i + 1] ~= v then K.fill(bb, cx + cell - 3, cy - 2, 6, cell + 4, K.BLACK) end
                if r < N and val[i + N] > 0 and val[i + N] ~= v then K.fill(bb, cx - 2, cy + cell - 3, cell + 4, 6, K.BLACK) end
            end
        end
        K.border(bb, x0 + ox - 3, y0 + oy - 3, N * cell + 6, N * cell + 6, 6, K.BLACK)
        if sel and not done then
            local r, c = rc(sel)
            K.rbox(bb, x0 + ox + (c - 1) * cell + 5, y0 + oy + (r - 1) * cell + 5, cell - 10, cell - 10, false, K.C.orange, 4, 6)
        end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            local gv, so = {}, {}
            for i = 1, N * N do gv[i] = P.giv[i] or 0; so[i] = P.sol[i] end
            st:saveSetting("game", { N = N, giv = gv, sol = so, val = val, level = level })
        end
        st:flush()
    end
    local function cellAt(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell), math.floor((ty - oy) / cell)
        if r >= 0 and r < N and c >= 0 and c < N then return r * N + c + 1 end
    end
    local function push(i) table.insert(undo, { i, val[i] }) if #undo > 400 then table.remove(undo, 1) end end
    local function after()
        analyse()
        if checkSolved() then done = true; sel = nil; brush = nil; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    local function set(i, d)
        if done or P.giv[i] then return false end
        push(i)
        val[i] = (val[i] == d) and 0 or d
        return true
    end
    local function digit(d)
        if done then return end
        if sel then
            if P.giv[sel] then return status("That number is part of the puzzle") end
            set(sel, d)
            return after()
        end
        -- nothing selected: the number becomes a brush
        if brush == d then brush = nil else brush = d end
        status(); G.redraw()
    end

    local saved = st:readSetting("game")
    if type(saved) == "table" and tonumber(saved.N) and type(saved.giv) == "table" and type(saved.sol) == "table" and saved.level == level then
        N = saved.N
        P = { N = N, giv = {}, sol = {} }
        val, undo = {}, {}
        for i = 1, N * N do
            if (saved.giv[i] or 0) > 0 then P.giv[i] = saved.giv[i] end
            P.sol[i] = saved.sol[i] or 0
            val[i] = (saved.val and saved.val[i]) or P.giv[i] or 0
        end
        done = false
    else
        newPuzzle()
    end
    analyse()

    local function fresh()
        local InfoMessage = require("ui/widget/infomessage")
        local m = InfoMessage:new{ text = "Making a puzzle…" }
        UIManager:show(m)
        UIManager:forceRePaint()
        local oldN = N
        newPuzzle()
        analyse()
        UIManager:close(m)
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
        local digits = {}
        for d = 1, 9 do digits[d] = { text = tostring(d), callback = function() digit(d) end } end
        G = K.game{ title = "Fillomino", color = K.rgb(0x2E, 0x5A, 0x7A), square = true, paint = paint, on_close = on_close,
            tap = function(tx, ty)
                local i = cellAt(tx, ty)
                if not i or done then return end
                if brush then
                    if P.giv[i] then return end
                    set(i, brush)
                    return after()
                end
                if sel == i then sel = nil else sel = i end
                status(); G.redraw()
            end,
            hold = function(tx, ty)
                local i = cellAt(tx, ty)
                if not i or done then return end
                if not P.giv[i] and val[i] > 0 then set(i, val[i]) return after() end
            end,
            rows = {
            digits,
            { { text = "Erase", callback = function()
                if sel and not P.giv[sel] and val[sel] > 0 then set(sel, val[sel]); after() end
              end },
              { text = "New", callback = function() fresh() end },
              { text = "Size…", callback = function() K.choose("Puzzle", LEVELS, function(i) level = i; fresh() end) end },
              { text = "Undo", callback = function()
                local u = table.remove(undo)
                if not u or done then return end
                val[u[1]] = u[2]
                after()
              end },
              { text = "Hint", callback = function()
                if done then return end
                local pick
                for i = 1, N * N do if val[i] > 0 and val[i] ~= P.sol[i] then pick = i break end end
                if pick then sel = pick; push(pick); val[pick] = 0; brush = nil; analyse(); save(); G.redraw(); return status("That number was wrong: cleared") end
                -- fill a square next to a numbered one if possible: easier to follow
                for i = 1, N * N do
                    if val[i] == 0 then
                        for _, q in ipairs(E.nbrs(N, i)) do if val[q] > 0 then pick = i break end end
                        if pick then break end
                    end
                end
                if not pick then for i = 1, N * N do if val[i] == 0 then pick = i break end end end
                if not pick then return end
                sel = pick; brush = nil
                push(pick); val[pick] = P.sol[pick]
                after()
              end } } } }
        status(); G.show()
    end
    build()
end
