-- Cruel: twelve piles of four, aces already home; build down in suit one card at a time, redeal without shuffling
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("cruel")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    local NP = 12
    local piles, found, sel, hist, moves, redeals, over, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 2, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        piles = {}
        for i = 1, NP do piles[i] = {} for _ = 1, 4 do table.insert(piles[i], table.remove(deck)) end end
        found = { 1, 1, 1, 1 }
        sel, hist, moves, redeals, over = nil, {}, 0, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local p = {}
        for i = 1, NP do p[i] = {} for k, x in ipairs(piles[i]) do p[i][k] = x end end
        return { piles = p, found = { found[1], found[2], found[3], found[4] }, moves = moves, redeals = redeals }
    end
    local function restore(s) piles, found, moves, redeals = s.piles, s.found, s.moves, s.redeals or 0 end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function home() return found[1] + found[2] + found[3] + found[4] end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function checkOver()
        if home() == 52 then
            over = string.format("You win! ★ All 52 cards home in %d moves, %d redeal%s", moves, redeals, redeals == 1 and "" or "s")
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function anyMove()
        for i = 1, NP do
            local c = piles[i][#piles[i]]
            if c then
                if found[c.s] == c.r - 1 then return true end
                for j = 1, NP do
                    local d = piles[j][#piles[j]]
                    if j ~= i and d and d.s == c.s and d.r == c.r + 1 then return true end
                end
            end
        end
        return false
    end
    -- the layout a redeal would give: piles gathered in order, dealt again in fours
    local function regather()
        local all = {}
        for i = 1, NP do for _, c in ipairs(piles[i]) do all[#all + 1] = c end end
        local np = {}
        for i = 1, NP do np[i] = {} end
        for k, c in ipairs(all) do table.insert(np[math.floor((k - 1) / 4) + 1], c) end
        return np
    end
    local function sameLayout(a, b)
        for i = 1, NP do
            if #a[i] ~= #b[i] then return false end
            for k = 1, #a[i] do if a[i][k] ~= b[i][k] then return false end end
        end
        return true
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        local stuck = not anyMove()
        local dead = stuck and sameLayout(piles, regather())
        G.set(string.format("Home %d/52 · moves %d · redeals %d · won %d of %d%s", home(), moves, redeals, stats.wins, stats.games,
            dead and " · stuck: New deal" or (stuck and " · no moves: Redeal" or "")))
    end

    -- ---------------------------------------------------------------- layout: foundations on top, two rows of six piles
    local GAP = 12
    local function geom(w, h)
        local cw = math.floor((w - GAP * 7) / 6)
        local ch = math.floor(cw * 1.4)
        local fcw = math.floor(cw * 0.8)
        local fch = math.floor(fcw * 1.4)
        local top = 10 + fch + 16
        local rowH = math.floor((h - top) / 2)
        return cw, ch, fcw, fch, top, rowH
    end
    local function pileXY(i, w, h)
        local cw, _, _, _, top, rowH = geom(w, h)
        local r, c = math.floor((i - 1) / 6), (i - 1) % 6
        return GAP + c * (cw + GAP), top + r * rowH
    end
    local function stepOf(i, w, h)
        local _, ch, _, _, _, rowH = geom(w, h)
        local n = #piles[i]
        local step = math.floor(ch * 0.3)
        if n > 1 then step = math.min(step, math.floor((rowH - ch - 10) / (n - 1))) end
        return step
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x40, 0x2A, 0x4A))
        local cw, ch, fcw, fch = geom(w, h)
        for s = 1, 4 do
            local fx = x + math.floor((w - 4 * fcw - 3 * 30) / 2) + (s - 1) * (fcw + 30)
            K.card(bb, fx, y + 10, fcw, fch, found[s], s, true)
        end
        for i = 1, NP do
            local px, py = pileXY(i, w, h)
            px, py = x + px, y + py
            local step = stepOf(i, w, h)
            if #piles[i] == 0 then K.rbox(bb, px, py, cw, ch, false, K.rgb(0x80, 0x68, 0x90), 2, 10) end
            for k, c in ipairs(piles[i]) do
                K.card(bb, px, py + (k - 1) * step, cw, ch, c.r, c.s, true, sel == i and k == #piles[i])
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function toFound(i)
        local c = piles[i][#piles[i]]
        if c and found[c.s] == c.r - 1 then
            push()
            table.remove(piles[i])
            found[c.s] = c.r
            moves = moves + 1
            return true
        end
    end
    local function after() sel = nil; checkOver(); save(); status(); G.redraw(over and true or (moves % 15 == 0)) end
    local function pileAt(tx, ty)
        local cw = geom(G.bw, G.bh)
        for i = 1, NP do
            local px, py = pileXY(i, G.bw, G.bh)
            local _, _, _, _, _, rowH = geom(G.bw, G.bh)
            if tx >= px - GAP / 2 and tx < px + cw + GAP / 2 and ty >= py and ty < py + rowH then return i end
        end
    end
    local function tap(tx, ty)
        if over then return end
        local _, _, _, _, top = geom(G.bw, G.bh)
        if ty < top - 6 then
            if sel and toFound(sel) then return after() end
            sel = nil; status(); return G.redraw()
        end
        local i = pileAt(tx, ty)
        if not i then return end
        if sel then
            if sel == i then
                if toFound(i) then return after() end
                sel = nil; status(); return G.redraw()
            end
            local c = piles[sel][#piles[sel]]
            local d = piles[i][#piles[i]]
            if d and d.s == c.s and d.r == c.r + 1 then
                push()
                table.remove(piles[sel])
                table.insert(piles[i], c)
                moves = moves + 1
                return after()
            end
            sel = nil
            if not d then status("Empty piles stay empty in Cruel"); return G.redraw() end
            if #piles[i] > 0 then sel = i end
            status("Build down in the same suit: a 7♥ goes on the 8♥"); return G.redraw()
        end
        if #piles[i] > 0 then sel = i end
        status(); G.redraw()
    end
    local function autoHome()
        if over then return end
        local any = true
        while any do
            any = false
            for i = 1, NP do if toFound(i) then any = true end end
        end
        after()
    end
    local function redeal()
        if over then return end
        local np = regather()
        if sameLayout(piles, np) then
            return status(anyMove() and "A redeal would change nothing yet: play some cards first" or "A redeal would change nothing: the deal is lost. Try New")
        end
        push()
        piles = np
        redeals = redeals + 1
        sel = nil
        save(); status(); G.redraw(true)
    end

    local saved = st:readSetting("game")
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okSaved(t)
        if type(t) ~= "table" or type(t.piles) ~= "table" or type(t.found) ~= "table" or type(t.moves) ~= "number" then return false end
        for i = 1, 4 do if not okn(t.found[i], 0, 13) then return false end end
        for i = 1, NP do
            if type(t.piles[i]) ~= "table" then return false end
            for _, c in ipairs(t.piles[i]) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
        end
        return true
    end
    if okSaved(saved) then
        local ok = pcall(restore, saved)
        if ok and #piles == NP then sel, hist, over = nil, {}, false else deal() end
    else deal() end
    G = K.game{ title = "Cruel", color = K.rgb(0x5A, 0x2A, 0x6A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function()
            K.confirm("Give up this deal and start a new one?", function() deal(); save(); status(); G.redraw(true) end)
          end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); sel, over = nil, false
            save(); status(); G.redraw()
          end },
          { text = "Redeal", callback = redeal },
          { text = "Home ▲", callback = autoHome } } } }
    status(); G.show()
end
