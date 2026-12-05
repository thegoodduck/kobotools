-- Seahaven Towers: ten columns built down in suit, four free cells (two start full); only kings fill empty columns
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("seahaven")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local NC, NCELL = 10, 4
    local cols, cells, found, sel, hist, moves, over, G
    -- cells[i] = card or false; found[s] = top rank (0 = empty)

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        cols = {}
        for i = 1, NC do cols[i] = {} for _ = 1, 5 do table.insert(cols[i], table.remove(deck)) end end
        cells = {}
        for i = 1, NCELL do cells[i] = (i == 2 or i == 3) and table.remove(deck) or false end
        found = { 0, 0, 0, 0 }
        sel, hist, moves, over = nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local c = {}
        for i = 1, NC do c[i] = {} for k, x in ipairs(cols[i]) do c[i][k] = x end end
        local ce = {}
        for i = 1, NCELL do ce[i] = cells[i] end
        return { cols = c, cells = ce, found = { found[1], found[2], found[3], found[4] }, moves = moves }
    end
    local function restore(s)
        cols, found, moves = s.cols, s.found, s.moves
        cells = {}
        for i = 1, NCELL do cells[i] = s.cells[i] or false end
    end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function home() return found[1] + found[2] + found[3] + found[4] end
    local function freeCells() local n = 0 for i = 1, NCELL do if not cells[i] then n = n + 1 end end return n end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function checkOver()
        if home() == 52 then
            over = "You win! ★ All 52 cards home"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function runFrom(i, k)
        local col = cols[i]
        for j = k, #col - 1 do
            if col[j + 1].s ~= col[j].s or col[j + 1].r ~= col[j].r - 1 then return false end
        end
        return true
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("Home %d/52 · free cells %d · moves %d · won %d of %d", home(), freeCells(), moves, stats.wins, stats.games))
    end

    -- ---------------------------------------------------------------- layout: cells + foundations on top, columns below
    local GAP = 6
    local function geom(w, h)
        local cw = math.floor((w - GAP * (NC + 1)) / NC)
        -- the top row: 4 cells, a space, 4 foundations
        local sw = math.min(cw + 16, math.floor((w - GAP * (NCELL + 5) - 16) / (NCELL + 4)))
        local sh = math.floor(sw * 1.4)
        local ch = math.floor(cw * 1.4)
        return sw, sh, cw, ch, 10 + sh + 24
    end
    local function cellX(i, sw) return GAP + (i - 1) * (sw + GAP) end
    local function foundX(s, sw) return GAP + 16 + (NCELL + s - 1) * (sw + GAP) end
    local function colX(i, cw) return GAP + (i - 1) * (cw + GAP) end
    local function stepOf(i, h)
        local _, _, cw, ch, ty = geom(G.bw, h)
        local n = #cols[i]
        local step = math.floor(ch * 0.4)
        if n > 1 then step = math.min(step, math.floor((h - ty - ch - 6) / (n - 1))) end
        return step, cw, ch, ty
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x1A, 0x5C, 0x5C))
        local sw, sh, cw, ch, ty = geom(w, h)
        local dim = K.rgb(0x5A, 0x88, 0xA8)
        for i = 1, NCELL do
            local cx = x + cellX(i, sw)
            local c = cells[i]
            if c then K.card(bb, cx, y + 10, sw, sh, c.r, c.s, true, sel and sel.cell == i)
            else K.rbox(bb, cx, y + 10, sw, sh, false, dim, 2, 8) end
        end
        for s = 1, 4 do
            local fx = x + foundX(s, sw)
            if found[s] > 0 then K.card(bb, fx, y + 10, sw, sh, found[s], s, true)
            else
                K.rbox(bb, fx, y + 10, sw, sh, false, K.C.lyellow, 3, 8)
                K.drawText(bb, K.SUITS[s], math.floor(sw * 0.5), fx, y + 10, sw, sh, K.C.lyellow, true)
            end
        end
        for i = 1, NC do
            local cx = x + colX(i, cw)
            local step = stepOf(i, h)
            if #cols[i] == 0 then
                K.rbox(bb, cx, y + ty, cw, ch, false, dim, 2, 10)
                K.drawText(bb, "K", math.floor(cw * 0.36), cx, y + ty, cw, ch, dim, true)
            end
            for k, c in ipairs(cols[i]) do
                K.card(bb, cx, y + ty + (k - 1) * step, cw, ch, c.r, c.s, true, sel and sel.col == i and k >= sel.k)
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function selCards()
        if sel.cell then return { cells[sel.cell] } end
        local t = {}
        for k = sel.k, #cols[sel.col] do t[#t + 1] = cols[sel.col][k] end
        return t
    end
    local function takeSel()
        if sel.cell then cells[sel.cell] = false
        else for _ = sel.k, #cols[sel.col] do table.remove(cols[sel.col]) end end
    end
    local function toFound()
        local cards = selCards()
        if #cards ~= 1 then return false end
        local c = cards[1]
        if found[c.s] ~= c.r - 1 then return false end
        push(); takeSel(); found[c.s] = c.r; moves = moves + 1
        return true
    end
    local function toCell()
        local cards = selCards()
        if #cards ~= 1 or sel.cell then return false end
        for i = 1, NCELL do
            if not cells[i] then push(); takeSel(); cells[i] = cards[1]; moves = moves + 1; return true end
        end
        return false
    end
    local function toCol(j)
        if sel.col == j then return false end
        local cards = selCards()
        local d = cols[j][#cols[j]]
        if d then
            if d.s ~= cards[1].s or d.r ~= cards[1].r + 1 then return false end
        elseif cards[1].r ~= 13 then
            return "king"
        end
        if #cards > freeCells() + 1 then return "cap" end
        push(); takeSel()
        for _, c in ipairs(cards) do table.insert(cols[j], c) end
        moves = moves + 1
        return true
    end
    local function after() sel = nil; checkOver(); save(); status(); G.redraw() end
    local function where(tx, ty)
        local sw, sh, cw, _, ty0 = geom(G.bw, G.bh)
        if ty < ty0 - 8 then
            for i = 1, NCELL do local cx = cellX(i, sw) if tx >= cx - GAP / 2 and tx < cx + sw + GAP / 2 then return { cell = i } end end
            if tx >= foundX(1, sw) - GAP then return { found = true } end
            return
        end
        local i = math.floor((tx - GAP / 2) / (cw + GAP)) + 1
        if i < 1 or i > NC then return end
        local step = stepOf(i, G.bh)
        local n = #cols[i]
        local k = n == 0 and 0 or math.min(n, math.max(1, math.floor((ty - ty0) / math.max(1, step)) + 1))
        return { col = i, k = k }
    end
    local function tap(tx, ty)
        if over then return end
        local t = where(tx, ty)
        if not t then return end
        if sel then
            local same = (t.cell and sel.cell == t.cell) or (t.col and sel.col == t.col and t.k >= sel.k)
            if same then
                -- tap again: home if it can go, else (from a column) into a free cell
                if toFound() or toCell() then return after() end
                sel = nil; status(); return G.redraw()
            end
            if t.found then
                if toFound() then return after() end
                sel = nil; status("That card can't go home yet"); return G.redraw()
            end
            if t.cell and not cells[t.cell] then
                if toCell() then return after() end
                sel = nil; status("Only one card fits in a cell"); return G.redraw()
            end
            if t.col then
                local r = toCol(t.col)
                if r == true then return after() end
                if r == "king" then sel = nil; status("Only a king (or a run from a king) can fill an empty column"); return G.redraw() end
                if r == "cap" then sel = nil; status(string.format("Too many cards: with %d free cells you can move %d at once", freeCells(), freeCells() + 1)); return G.redraw() end
            end
            sel = nil
        end
        if t.cell and cells[t.cell] then sel = { cell = t.cell }
        elseif t.col and t.k > 0 then
            local k = t.k
            if not runFrom(t.col, k) then k = #cols[t.col] end
            sel = { col = t.col, k = k }
        end
        status(); G.redraw()
    end
    local function autoHome()
        if over then return end
        local pushed = false
        local moved = true
        while moved do
            moved = false
            for i = 1, NCELL do
                local c = cells[i]
                if c and found[c.s] == c.r - 1 then
                    if not pushed then push() pushed = true end
                    cells[i] = false; found[c.s] = c.r; moves = moves + 1; moved = true
                end
            end
            for i = 1, NC do
                local c = cols[i][#cols[i]]
                if c and found[c.s] == c.r - 1 then
                    if not pushed then push() pushed = true end
                    table.remove(cols[i]); found[c.s] = c.r; moves = moves + 1; moved = true
                end
            end
        end
        after()
    end

    local saved = st:readSetting("game")
    if type(saved) == "table" and type(saved.cols) == "table" and type(saved.cells) == "table" and type(saved.found) == "table" then
        local ok = pcall(restore, saved)
        if ok and #cols == NC then sel, hist, over = nil, {}, false else deal() end
    else deal() end
    G = K.game{ title = "Seahaven Towers", color = K.rgb(0x1A, 0x5C, 0x5C), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); sel, over = nil, false
            save(); status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
