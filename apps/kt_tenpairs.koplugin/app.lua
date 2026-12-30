-- Ten Pairs: Clear the number grid by matching pairs that sum to 10 or are equal; neighbours only. Endless
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("tenpairs")
    local best = st:readSetting("best", 0)
    if type(best) ~= "number" then best = 0 end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local cells, sel, score, adds, G -- cells: array of numbers, 0 = crossed out
    local COLS = 9
    local function setup()
        cells = {}
        for i = 1, 27 do cells[i] = math.random(1, 9) end
        sel, score, adds = nil, 0, 0
    end
    local function rc(i) return math.floor((i - 1) / COLS), (i - 1) % COLS end
    local function at(r, c) return cells[r * COLS + c + 1] or 0 end
    local function connected(a, b)
        if a > b then a, b = b, a end
        local ok = true
        for k = a + 1, b - 1 do if cells[k] ~= 0 then ok = false break end end
        if ok then return true end
        local ra, ca = rc(a); local rb, cb = rc(b)
        local dr, dc = rb - ra, cb - ca
        if not (dr == 0 or dc == 0 or math.abs(dr) == math.abs(dc)) then return false end
        local sr, sc = dr == 0 and 0 or (dr > 0 and 1 or -1), dc == 0 and 0 or (dc > 0 and 1 or -1)
        local r, c = ra + sr, ca + sc
        while r ~= rb or c ~= cb do
            if at(r, c) ~= 0 then return false end
            r, c = r + sr, c + sc
        end
        return true
    end
    local function left() local n = 0 for i = 1, #cells do if cells[i] ~= 0 then n = n + 1 end end return n end
    local function compact()
        local out = {}
        local rows = math.ceil(#cells / COLS)
        for r = 0, rows - 1 do
            local empty = true
            for c = 1, COLS do local v = cells[r * COLS + c]; if v and v ~= 0 then empty = false end end
            if empty then score = score + 20
            else for c = 1, COLS do local v = cells[r * COLS + c]; if v then out[#out + 1] = v end end end
        end
        while #out > 0 and out[#out] == 0 do out[#out] = nil end
        cells = out
    end
    local function status() G.set(left() == 0 and ("Board cleared! Score " .. score) or string.format("Score %d   numbers left %d   adds %d   best %d", score, left(), adds, best)) end
    local function geo(w, h)
        local cs = math.floor(w / COLS)
        local rows = math.ceil(#cells / COLS)
        return cs, math.max(0, rows - math.floor(h / cs))
    end
    local function paint(bb, x, y, w, h)
        local cs, first = geo(w, h)
        for i = 1, #cells do
            local r, c = rc(i)
            if r >= first then
                local cx, cy = x + c * cs, y + (r - first) * cs
                local v = cells[i]
                if v ~= 0 then
                    K.rbox(bb, cx + 4, cy + 4, cs - 8, cs - 8, sel == i and K.C.yellow or K.LSEQ[(v - 1) % #K.LSEQ + 1], sel == i and K.C.orange or K.GRAY, sel == i and 5 or 1, 12)
                    K.drawText(bb, v, math.floor(cs * 0.5), cx, cy, cs, cs, v == 4 and K.BLACK or K.SEQ[(v - 1) % #K.SEQ + 1], true)
                else K.circle(bb, cx + cs / 2, cy + cs / 2, 4, K.LIGHT) end
            end
        end
    end
    -- undo: pairs crossed out and numbers added (selecting a number isn't a move)
    local U = K.undo(function() return { cells = cells, score = score, adds = adds } end, 200,
        function(t) cells, score, adds, sel = t.cells, t.score, t.adds, nil end)
    local tap
    tap = U.wrap(function(tx, ty)
        local cs, first = geo(G.bw, G.bh)
        local i = (math.floor(ty / cs) + first) * COLS + math.floor(tx / cs) + 1
        if not cells[i] or cells[i] == 0 then return end
        if sel and sel ~= i then
            local a, b = cells[sel], cells[i]
            if (a == b or a + b == 10) and connected(sel, i) then
                cells[sel], cells[i] = 0, 0
                score = score + 10
                compact()
                if score > best then best = score; st:saveSetting("best", best); st:flush() end
            end
            sel = nil
        else sel = (sel == i) and nil or i end
        status(); G.redraw(left() == 0)
    end)
    setup()
    G = K.game{ keep = { app = "tenpairs",
        get = function() if left() == 0 then return nil end return { cells = cells, score = score, adds = adds } end,
        set = function(t)
            -- a damaged saved game is dropped for a new one: check everything before using any of it
            if type(t.cells) ~= "table" or #t.cells == 0 or (t.score ~= nil and not okn(t.score, 0, math.huge)) or (t.adds ~= nil and not okn(t.adds, 0, math.huge)) then return false end
            for i = 1, #t.cells do if not okn(t.cells[i], 0, 9) then return false end end
            cells, score, adds, sel = t.cells, t.score or 0, t.adds or 0, nil end },
        title = "Ten Pairs", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Add numbers", bg = K.C.lteal, callback = U.wrap(function()
            local rest = {}
            for k = 1, #cells do if cells[k] ~= 0 then rest[#rest + 1] = cells[k] end end
            -- each press doubles the numbers left: without a cap a few presses make a board of
            -- thousands of cells that the Kobo can no longer draw or undo in reasonable time
            if #cells + #rest > 63 * COLS then G.set("The board is full: cross out some pairs first"); return end
            for _, v in ipairs(rest) do cells[#cells + 1] = v end
            adds = adds + 1; sel = nil
            status(); G.redraw() end) },
          { text = "↶ Undo", callback = function()
              if U.pop() then status() else G.set("Nothing to undo") end
              G.redraw() end },
          { text = "New game", callback = function() setup(); U.reset(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Ten Pairs", "Tap two numbers that are equal or add up to 10 to cross them out. They must be neighbours — side by side, above/below or diagonal — with only crossed-out cells between them, or follow each other in reading order (across the end of a line). Empty rows disappear (+20). Stuck? 'Add numbers' copies all remaining numbers onto the end.") end } } } }
    status(); G.show()
end
