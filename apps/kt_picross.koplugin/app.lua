-- Picross Endless: Endless generated picture-logic puzzles with growing grids and colour fills
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("picross")
    local level = st:readSetting("level", 1)
    if type(level) ~= "number" or level % 1 ~= 0 or level < 1 then level = 1 end -- a damaged level starts over at 1
    local N, sol, g, rowC, colC, G
    local function clues(line)
        local c, run = {}, 0
        for _, v in ipairs(line) do if v then run = run + 1 elseif run > 0 then c[#c + 1] = run; run = 0 end end
        if run > 0 then c[#c + 1] = run end
        if #c == 0 then c[1] = 0 end
        return c
    end
    local function setup()
        N = math.min(15, 5 + math.floor((level - 1) / 2))
        sol = {}
        -- smoothed random picture: blobs look like pictures and give friendlier clues
        local filled = 0
        repeat
        for r = 1, N do sol[r] = {} for c = 1, N do sol[r][c] = math.random() < 0.58 end end
        for _ = 1, 2 do
            local nxt = {}
            for r = 1, N do nxt[r] = {} for c = 1, N do
                local n = 0
                for dr = -1, 1 do for dc = -1, 1 do if sol[r + dr] and sol[r + dr][c + dc] then n = n + 1 end end end
                nxt[r][c] = n >= 5 or (n == 4 and sol[r][c])
            end end
            sol = nxt
        end
        filled = 0
        for r = 1, N do for c = 1, N do if sol[r][c] then filled = filled + 1 end end end
        until filled >= N * N * 0.35 and filled <= N * N * 0.75
        rowC, colC = {}, {}
        for r = 1, N do rowC[r] = clues(sol[r]) end
        for c = 1, N do local col = {} for r = 1, N do col[r] = sol[r][c] end colC[c] = clues(col) end
        g = {}
        for r = 1, N do g[r] = {} end
    end
    local function solved()
        for r = 1, N do local l = {} for c = 1, N do l[c] = g[r][c] == 1 end if table.concat(clues(l), ",") ~= table.concat(rowC[r], ",") then return false end end
        for c = 1, N do local l = {} for r = 1, N do l[r] = g[r][c] == 1 end if table.concat(clues(l), ",") ~= table.concat(colC[c], ",") then return false end end
        return true
    end
    local function status() G.set(solved() and ("Level " .. level .. " picture complete! → Next") or ("Level " .. level .. "  " .. N .. "×" .. N .. "  tap: fill / cross / clear")) end
    local function geo(w, h)
        local maxr, maxc = 0, 0
        for r = 1, N do maxr = math.max(maxr, #rowC[r]) end
        for c = 1, N do maxc = math.max(maxc, #colC[c]) end
        local cell = math.floor(math.min(w / (N + maxr * 0.6), h / (N + maxc * 0.6)))
        return cell, math.floor(maxr * cell * 0.6), math.floor(maxc * cell * 0.6)
    end
    local function paint(bb, x, y, w, h)
        local cell, lw, th = geo(w, h)
        local fs = math.max(14, math.floor(cell * 0.42))
        local done = solved()
        for r = 1, N do
            local t = table.concat(rowC[r], " ")
            K.fill(bb, x, y + th + (r - 1) * cell, lw - 4, cell, r % 2 == 0 and K.C.lblue or K.WHITE)
            K.drawTextL(bb, t, fs, x + lw - 8 - K.textWidth(t, fs), y + th + (r - 1) * cell + (cell - fs * 1.3) / 2, K.BLACK)
        end
        for c = 1, N do
            K.fill(bb, x + lw + (c - 1) * cell, y, cell, th - 4, c % 2 == 0 and K.C.lblue or K.WHITE)
            for i, v in ipairs(colC[c]) do K.drawText(bb, v, fs, x + lw + (c - 1) * cell, y + th - 4 - (#colC[c] - i + 1) * fs * 1.15, cell, fs * 1.15, K.BLACK) end
        end
        for r = 1, N do for c = 1, N do
            local cx, cy = x + lw + (c - 1) * cell, y + th + (r - 1) * cell
            local v = g[r][c]
            K.box(bb, cx, cy, cell, cell, v == 1 and (done and K.SEQ[((r + c) % 6) + 1] or K.C.navy) or K.WHITE, K.LIGHT, 1)
            if v == 2 then K.drawText(bb, "✕", math.floor(cell * 0.6), cx, cy, cell, cell, K.GRAY) end
        end end
        for k = 0, N, 5 do
            K.fill(bb, x + lw + k * cell - 1, y + th, 3, N * cell, K.BLACK)
            K.fill(bb, x + lw, y + th + k * cell - 1, N * cell, 3, K.BLACK)
        end
    end
    local function tap(tx, ty)
        local cell, lw, th = geo(G.bw, G.bh)
        local c, r = math.floor((tx - lw) / cell) + 1, math.floor((ty - th) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        g[r][c] = ((g[r][c] or 0) + 1) % 3
        if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(solved())
    end
    setup()
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "picross",
        get = function() if solved() then return nil end return { level = level, N = N, sol = sol, g = g, rowC = rowC, colC = colC } end,
        set = function(t)
            -- a damaged saved picture is dropped for a new one; the clues are worked out again from the picture
            if t.level ~= level or type(t.g) ~= "table" or type(t.sol) ~= "table" or t.N ~= N then return false end
            for r = 1, N do
                if type(t.sol[r]) ~= "table" or type(t.g[r]) ~= "table" then return false end
                for c = 1, N do
                    local v = t.g[r][c]
                    if type(t.sol[r][c]) ~= "boolean" or (v ~= nil and v ~= 0 and v ~= 1 and v ~= 2) then return false end
                end
            end
            local rc, cc = {}, {}
            for r = 1, N do rc[r] = clues(t.sol[r]) end
            for c = 1, N do local col = {} for r = 1, N do col[r] = t.sol[r][c] end cc[c] = clues(col) end
            sol, g, rowC, colC = t.sol, t.g, rc, cc
        end },
        title = "Picross Endless", color = K.C.navy, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do g[r] = {} end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Check", callback = function() local bad = 0 for r = 1, N do for c = 1, N do if g[r][c] == 1 and not sol[r][c] then bad = bad + 1 end end end K.info(bad == 0 and "No wrong fills so far" or (bad .. " filled cell(s) are wrong"), 3) end },
          { text = "Rules", callback = function() K.viewer("Picross", "Numbers tell you the runs of filled cells in each row (left) and column (top), in order, with at least one gap between runs. Tap a cell to fill it, again to mark it empty (✕), again to clear. When every clue is satisfied the picture lights up in colour.") end } } } }
    status(); G.show()
end
