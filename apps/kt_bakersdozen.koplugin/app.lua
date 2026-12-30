-- Baker's Dozen: thirteen columns of four, kings tucked underneath; build down by rank, one card at a time
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bakersdozen")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    local NC = 13
    local cols, found, sel, hist, moves, over, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        cols = {}
        for i = 1, NC do
            local col = {}
            for _ = 1, 4 do col[#col + 1] = table.remove(deck) end
            -- kings go to the bottom of their column (keeping order otherwise)
            local kings, rest = {}, {}
            for _, c in ipairs(col) do if c.r == 13 then kings[#kings + 1] = c else rest[#rest + 1] = c end end
            for _, c in ipairs(rest) do kings[#kings + 1] = c end
            cols[i] = kings
        end
        found = { 0, 0, 0, 0 }
        sel, hist, moves, over = nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local c = {}
        for i = 1, NC do c[i] = {} for k, x in ipairs(cols[i]) do c[i][k] = x end end
        return { cols = c, found = { found[1], found[2], found[3], found[4] }, moves = moves }
    end
    local function restore(s) cols, found, moves = s.cols, s.found, s.moves end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function home() return found[1] + found[2] + found[3] + found[4] end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function checkOver()
        if home() == 52 then
            over = "You win! ★ All 52 cards home"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function anyMove()
        for i = 1, NC do
            local c = cols[i][#cols[i]]
            if c then
                if found[c.s] == c.r - 1 then return true end
                for j = 1, NC do
                    local d = cols[j][#cols[j]]
                    if j ~= i and d and d.r == c.r + 1 then return true end
                end
            end
        end
        return false
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("Home %d/52 · moves %d · won %d of %d%s", home(), moves, stats.wins, stats.games,
            anyMove() and "" or " · no moves left"))
    end

    -- ---------------------------------------------------------------- layout: foundations on top, 13 columns
    local GAP = 6
    local function geom(w, h)
        local cw = math.floor((w - GAP * (NC + 1)) / NC)
        local ch = math.floor(cw * 1.45)
        local fcw = math.floor(cw * 1.5)
        local fch = math.floor(fcw * 1.4)
        return cw, ch, fcw, fch, 10 + fch + 26
    end
    local function colX(i, cw) return GAP + (i - 1) * (cw + GAP) end
    local function foundX(s, w, fcw) return math.floor((w - 4 * fcw - 3 * 20) / 2) + (s - 1) * (fcw + 20) end
    local function stepOf(i, h)
        local cw, ch, _, _, ty = geom(G.bw, h)
        local n = #cols[i]
        local step = math.floor(ch * 0.42)
        if n > 1 then step = math.min(step, math.floor((h - ty - ch - 6) / (n - 1))) end
        return step, cw, ch, ty
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x5A, 0x3A, 0x22))
        local cw, ch, fcw, fch, ty = geom(w, h)
        for s = 1, 4 do
            local fx = x + foundX(s, w, fcw)
            if found[s] > 0 then K.card(bb, fx, y + 10, fcw, fch, found[s], s, true)
            else
                K.rbox(bb, fx, y + 10, fcw, fch, false, K.rgb(0xC0, 0x98, 0x70), 3, 10)
                K.drawText(bb, K.SUITS[s], math.floor(fcw * 0.5), fx, y + 10, fcw, fch, K.rgb(0xC0, 0x98, 0x70), true)
            end
        end
        for i = 1, NC do
            local cx = x + colX(i, cw)
            local step = stepOf(i, h)
            if #cols[i] == 0 then K.rbox(bb, cx, y + ty, cw, ch, false, K.rgb(0x80, 0x60, 0x40), 2, 8) end
            for k, c in ipairs(cols[i]) do
                K.card(bb, cx, y + ty + (k - 1) * step, cw, ch, c.r, c.s, true, sel == i and k == #cols[i])
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function toFound(i)
        local c = cols[i][#cols[i]]
        if c and found[c.s] == c.r - 1 then
            push()
            table.remove(cols[i])
            found[c.s] = c.r
            moves = moves + 1
            return true
        end
    end
    local function after() sel = nil; checkOver(); save(); status(); G.redraw() end
    local function colAt(tx) local cw = geom(G.bw, G.bh) local i = math.floor((tx - GAP / 2) / (cw + GAP)) + 1 if i >= 1 and i <= NC then return i end end
    local function tap(tx, ty)
        if over then return end
        local _, _, _, _, ty0 = geom(G.bw, G.bh)
        if ty < ty0 - 8 then
            -- foundation row: send the selected card home
            if sel and toFound(sel) then return after() end
            sel = nil; status(); return G.redraw()
        end
        local i = colAt(tx)
        if not i then return end
        if sel then
            if sel == i then
                if toFound(i) then return after() end
                sel = nil; status(); return G.redraw()
            end
            local c = cols[sel][#cols[sel]]
            local d = cols[i][#cols[i]]
            if d and d.r == c.r + 1 then
                push()
                table.remove(cols[sel])
                table.insert(cols[i], c)
                moves = moves + 1
                return after()
            end
            if not d then
                sel = nil; status("Empty columns stay empty in Baker's Dozen"); return G.redraw()
            end
            sel = nil
        end
        if #cols[i] > 0 then sel = i end
        status(); G.redraw()
    end
    local function autoHome()
        if over then return end
        local any = true
        while any do
            any = false
            for i = 1, NC do if toFound(i) then any = true end end
        end
        after()
    end

    local saved = st:readSetting("game")
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okSaved(t)
        if type(t) ~= "table" or type(t.cols) ~= "table" or type(t.found) ~= "table" or type(t.moves) ~= "number" then return false end
        for i = 1, 4 do if not okn(t.found[i], 0, 13) then return false end end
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
    G = K.game{ title = "Baker's Dozen", color = K.rgb(0x8A, 0x55, 0x2A), paint = paint, tap = tap, on_close = on_close, rows = {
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
