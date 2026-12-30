-- Simple Simon: all cards face up in ten columns; build down regardless of suit, move runs of one suit, clear K–A suits
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("simplesimon")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- a damaged tally keeps what is readable
    if type(stats) ~= "table" then stats = {} end
    if type(stats.games) ~= "number" then stats.games = 0 end
    if type(stats.wins) ~= "number" then stats.wins = 0 end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local NC = 10
    local cols, done, sel, hist, moves, over, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        cols = {}
        local counts = { 8, 8, 8, 7, 6, 5, 4, 3, 2, 1 }
        for i = 1, NC do cols[i] = {} for _ = 1, counts[i] do table.insert(cols[i], table.remove(deck)) end end
        done, sel, hist, moves, over = {}, nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local c = {}
        for i = 1, NC do c[i] = {} for k, x in ipairs(cols[i]) do c[i][k] = x end end
        local d = {}
        for k, x in ipairs(done) do d[k] = x end
        return { cols = c, done = d, moves = moves }
    end
    local function restore(s) cols, done, moves = s.cols, s.done, s.moves end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    -- the run of one suit at the bottom of column i starts at this index
    local function runStart(i)
        local col = cols[i]
        local k = #col
        while k > 1 and col[k - 1].s == col[k].s and col[k - 1].r == col[k].r + 1 do k = k - 1 end
        return k
    end
    -- clear any complete K..A run of one suit at the bottom of a column
    local function clearSuits()
        for i = 1, NC do
            local col = cols[i]
            local n = #col
            if n >= 13 and col[n].r == 1 then
                local k = runStart(i)
                if col[k].r == 13 and n - k + 1 == 13 then
                    done[#done + 1] = col[k].s
                    for _ = 1, 13 do table.remove(col) end
                end
            end
        end
        if #done == 4 then
            over = "You win! ★ All four suits cleared"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("Suits cleared %d/4 · moves %d · won %d of %d", #done, moves, stats.wins, stats.games))
    end

    -- ---------------------------------------------------------------- layout
    local GAP = 6
    local function geom(w, h)
        local cw = math.floor((w - GAP * (NC + 1)) / NC)
        local ch = math.floor(cw * 1.4)
        return cw, ch, 10 + 50
    end
    local function colX(i, cw) return GAP + (i - 1) * (cw + GAP) end
    local function stepOf(i, h)
        local cw, ch, ty = geom(G.bw, h)
        local n = #cols[i]
        local step = math.floor(ch * 0.36)
        if n > 1 then step = math.min(step, math.floor((h - ty - ch - 6) / (n - 1))) end
        return step, cw, ch, ty
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x24, 0x5C, 0x4A))
        local cw, ch, ty = geom(w, h)
        -- cleared suits along the top
        for k = 1, 4 do
            local bx = x + w - k * 56 - 6
            if done[k] then K.rbox(bb, bx, y + 8, 50, 40, K.WHITE, false, 0, 6); K.drawText(bb, K.SUITS[done[k]], 30, bx, y + 8, 50, 40, K.suitColor(done[k]), true)
            else K.rbox(bb, bx, y + 8, 50, 40, false, K.rgb(0x60, 0x90, 0x80), 2, 6) end
        end
        K.drawTextL(bb, "Clear K → A runs of one suit", 24, x + 12, y + 16, K.rgb(0xC8, 0xE0, 0xD6))
        for i = 1, NC do
            local cx = x + colX(i, cw)
            local step = stepOf(i, h)
            if #cols[i] == 0 then K.rbox(bb, cx, y + ty, cw, ch, false, K.rgb(0x60, 0x90, 0x80), 2, 8) end
            for k, c in ipairs(cols[i]) do
                K.card(bb, cx, y + ty + (k - 1) * step, cw, ch, c.r, c.s, true, sel and sel.col == i and k >= sel.k)
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function where(tx, ty)
        local cw = geom(G.bw, G.bh)
        local i = math.floor((tx - GAP / 2) / (cw + GAP)) + 1
        if i < 1 or i > NC then return end
        local step, _, _, ty0 = stepOf(i, G.bh)
        local n = #cols[i]
        local k = n == 0 and 0 or math.min(n, math.max(1, math.floor((ty - ty0) / math.max(1, step)) + 1))
        return i, k
    end
    local function moveTo(j)
        local from = cols[sel.col]
        local first = from[sel.k]
        local d = cols[j][#cols[j]]
        if d and d.r ~= first.r + 1 then return false end
        push()
        local cards = {}
        for k = sel.k, #from do cards[#cards + 1] = from[k] end
        for _ = 1, #cards do table.remove(from) end
        for _, c in ipairs(cards) do table.insert(cols[j], c) end
        moves = moves + 1
        return true
    end
    local function after() sel = nil; clearSuits(); save(); status(); G.redraw() end
    local function tap(tx, ty)
        if over then return end
        local i, k = where(tx, ty)
        if not i then return end
        if sel then
            if i ~= sel.col then
                if moveTo(i) then return after() end
                sel = nil
                status("That run can only go on a card one higher, or into an empty column")
                return G.redraw()
            end
            sel = nil
            status(); return G.redraw()
        end
        if k > 0 then
            local rs = runStart(i)
            sel = { col = i, k = math.max(k, rs) }
        end
        status(); G.redraw()
    end

    local saved = st:readSetting("game")
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or type(t.cols) ~= "table" or type(t.done) ~= "table" or #t.done > 4 or not okn(t.moves, 0, math.huge) then return false end
        for _, x in ipairs(t.done) do if not okn(x, 1, 4) then return false end end
        for i = 1, NC do
            if type(t.cols[i]) ~= "table" then return false end
            for _, c in ipairs(t.cols[i]) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
        end
        return true
    end
    if okSaved(saved) then
        local ok = pcall(restore, saved)
        if ok and #cols == NC then sel, hist, over = nil, {}, false else deal() end
    else deal() end
    G = K.game{ title = "Simple Simon", color = K.rgb(0x24, 0x5C, 0x4A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); sel, over = nil, false
            save(); status(); G.redraw()
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
