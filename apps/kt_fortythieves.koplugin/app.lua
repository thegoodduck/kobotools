-- Forty Thieves: two-deck patience: ten columns built down in suit, eight foundations, one pass through the stock
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("fortythieves")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    local NC = 10
    local cols, found, stock, waste, sel, hist, moves, over, G
    -- found[f] = { s = suit, r = top rank } or nil; cards { r = 1..13, s = 1..4 }

    local function deal()
        local deck = {}
        for _ = 1, 2 do for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end end
        K.shuffle(deck)
        cols, found, waste = {}, {}, {}
        for i = 1, NC do cols[i] = {} for _ = 1, 4 do table.insert(cols[i], table.remove(deck)) end end
        stock = deck
        sel, hist, moves, over = nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function copyCards(t) local o = {} for i, c in ipairs(t) do o[i] = c end return o end
    local function snapshot()
        local c = {}
        for i = 1, NC do c[i] = copyCards(cols[i]) end
        local f = {}
        for i = 1, 8 do if found[i] then f[i] = { s = found[i].s, r = found[i].r } end end
        return { cols = c, found = f, stock = copyCards(stock), waste = copyCards(waste), moves = moves }
    end
    local function restore(s)
        cols, stock, waste, moves = s.cols, s.stock, s.waste, s.moves
        found = {}
        for i = 1, 8 do if s.found[i] then found[i] = { s = s.found[i].s, r = s.found[i].r } end end
    end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function onFound() local n = 0 for i = 1, 8 do if found[i] then n = n + found[i].r end end return n end
    local function empties(except) local n = 0 for i = 1, NC do if #cols[i] == 0 and i ~= except then n = n + 1 end end return n end

    local function save()
        st:saveSetting("game", not over and snapshot() or nil)
        st:flush()
    end
    -- which foundation takes card c (nil if none)
    local function foundFor(c)
        for i = 1, 8 do local f = found[i] if f and f.s == c.s and f.r == c.r - 1 then return i end end
        if c.r == 1 then for i = 1, 8 do if not found[i] then return i end end end
    end
    -- the run starting at column i, card k: same suit, each one lower (else nil)
    local function runOk(i, k)
        local col = cols[i]
        for j = k, #col - 1 do
            if col[j + 1].s ~= col[j].s or col[j + 1].r ~= col[j].r - 1 then return false end
        end
        return true
    end
    -- how many cards can move to column j at once (single moves through empty columns)
    local function capacity(from, j)
        local e = empties(from)
        if #cols[j] == 0 then e = e - 1 end
        return 2 ^ math.max(0, e)
    end
    local function checkOver()
        if onFound() == 104 then
            over = "You win! ★ All 104 cards home"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end

    -- ---------------------------------------------------------------- layout
    local GAP = 8
    local function geom(w, h)
        local cw = math.floor((w - GAP * (NC + 1)) / NC)
        local ch = math.floor(cw * 1.4)
        return cw, ch, 10, 10 + ch + 24 -- card w, h, top row y, columns y
    end
    local function colX(i, cw) return GAP + (i - 1) * (cw + GAP) end
    local function steps(i, h)
        local cw, ch, _, ty = geom(G.bw, h)
        local n = #cols[i]
        local step = math.floor(ch * 0.34)
        if n > 1 then step = math.min(step, math.floor((h - ty - ch - 6) / (n - 1))) end
        return step, cw, ch, ty
    end
    local function status()
        if over then G.set(over) return end
        G.set(string.format("Stock %d · home %d/104 · moves %d · won %d of %d", #stock, onFound(), moves, stats.wins, stats.games))
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw, ch, fy, ty = geom(w, h)
        -- top row: stock, waste, then the 8 foundations
        local sx = x + colX(1, cw)
        if #stock > 0 then
            K.card(bb, sx, y + fy, cw, ch, 1, 1, false)
            K.drawText(bb, tostring(#stock), 22, sx, y + fy + ch, cw, 24, K.WHITE, true)
        else
            K.rbox(bb, sx, y + fy, cw, ch, false, K.C.lgreen, 3, 10)
        end
        local wx = x + colX(2, cw)
        if #waste > 0 then
            local c = waste[#waste]
            K.card(bb, wx, y + fy, cw, ch, c.r, c.s, true, sel and sel.waste)
        else
            K.rbox(bb, wx, y + fy, cw, ch, false, K.rgb(0x40, 0x80, 0x50), 2, 10)
        end
        for f = 1, 8 do
            local fx = x + colX(f + 2, cw)
            if found[f] then K.card(bb, fx, y + fy, cw, ch, found[f].r, found[f].s, true)
            else
                K.rbox(bb, fx, y + fy, cw, ch, false, K.rgb(0x40, 0x80, 0x50), 2, 10)
                K.drawText(bb, "A", 30, fx, y + fy, cw, ch, K.rgb(0x40, 0x80, 0x50), true)
            end
        end
        for i = 1, NC do
            local cx = x + colX(i, cw)
            local step = steps(i, h)
            if #cols[i] == 0 then K.rbox(bb, cx, y + ty, cw, ch, false, K.rgb(0x40, 0x80, 0x50), 2, 10) end
            for k, c in ipairs(cols[i]) do
                local isSel = sel and sel.col == i and k >= sel.k
                K.card(bb, cx, y + ty + (k - 1) * step, cw, ch, c.r, c.s, true, isSel)
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function moveTo(target)
        -- target: { found = true } or { col = j }; returns true if moved
        local cards
        if sel.waste then cards = { waste[#waste] }
        else
            cards = {}
            for k = sel.k, #cols[sel.col] do cards[#cards + 1] = cols[sel.col][k] end
        end
        if target.found then
            if #cards ~= 1 then return false end
            local f = foundFor(cards[1])
            if not f then return false end
            push()
            if sel.waste then table.remove(waste) else table.remove(cols[sel.col]) end
            found[f] = { s = cards[1].s, r = cards[1].r }
        else
            local j = target.col
            if not sel.waste and j == sel.col then return false end
            local dest = cols[j][#cols[j]]
            if dest and (dest.s ~= cards[1].s or dest.r ~= cards[1].r + 1) then return false end
            if #cards > capacity(sel.waste and 0 or sel.col, j) then return "cap" end
            push()
            if sel.waste then table.remove(waste)
            else for _ = 1, #cards do table.remove(cols[sel.col]) end end
            for _, c in ipairs(cards) do table.insert(cols[j], c) end
        end
        moves = moves + 1
        return true
    end
    local function after()
        sel = nil
        checkOver(); save(); status(); G.redraw()
    end
    local function where(tx, ty)
        local cw, ch, fy, ty0 = geom(G.bw, G.bh)
        local i = math.floor((tx - GAP / 2) / (cw + GAP)) + 1
        if i < 1 or i > NC then return end
        if ty < ty0 - 6 then
            if i == 1 then return { stock = true } elseif i == 2 then return { waste = true } else return { found = true } end
        end
        -- which card of column i
        local step = steps(i, G.bh)
        local n = #cols[i]
        local k = n == 0 and 0 or math.min(n, math.max(1, math.floor((ty - ty0) / math.max(1, step)) + 1))
        return { col = i, k = k }
    end
    local function tap(tx, ty)
        if over then return end
        local t = where(tx, ty)
        if not t then return end
        if t.stock then
            sel = nil
            if #stock == 0 then status(); return G.set("The stock is used up: one pass only") end
            push()
            table.insert(waste, table.remove(stock))
            moves = moves + 1
            return after()
        end
        if sel then
            -- tapping the selection again sends it home if it can go
            if (t.waste and sel.waste) or (t.col and t.col == sel.col and t.k >= sel.k) then
                local r = moveTo({ found = true })
                if r == true then return after() end
                sel = nil; status(); return G.redraw()
            end
            if t.found or t.col then
                local r = moveTo(t.found and { found = true } or { col = t.col })
                if r == true then return after() end
                if r == "cap" then
                    -- say why, rather than picking up the tapped column (which hid this message)
                    sel = nil
                    G.set("Too many cards to move at once: free a column first")
                    return G.redraw()
                end
            end
            sel = nil
            G.redraw()
            if not t.waste and not (t.col and t.k > 0) then return end
        end
        if t.waste and #waste > 0 then sel = { waste = true }
        elseif t.col and t.k > 0 then
            -- pick from the tapped card down, if it is a run; else just the top card
            local k = t.k
            if not runOk(t.col, k) then k = #cols[t.col] end
            sel = { col = t.col, k = k }
        end
        status(); G.redraw()
    end
    local function autoHome()
        if over then return end
        local moved = true
        local any = false
        while moved do
            moved = false
            if #waste > 0 and foundFor(waste[#waste]) then
                if not any then push() any = true end
                local c = table.remove(waste)
                found[foundFor(c)] = { s = c.s, r = c.r }
                moved = true; moves = moves + 1
            end
            for i = 1, NC do
                local c = cols[i][#cols[i]]
                if c and foundFor(c) then
                    if not any then push() any = true end
                    table.remove(cols[i])
                    found[foundFor(c)] = { s = c.s, r = c.r }
                    moved = true; moves = moves + 1
                end
            end
        end
        sel = nil
        checkOver(); save(); status(); G.redraw()
    end

    local saved = st:readSetting("game")
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okCard(c) return type(c) == "table" and okn(c.r, 1, 13) and okn(c.s, 1, 4) end
    local function okPile(p) if type(p) ~= "table" then return false end for _, c in ipairs(p) do if not okCard(c) then return false end end return true end
    local function okSaved(t)
        if type(t) ~= "table" or type(t.cols) ~= "table" or type(t.found) ~= "table" or type(t.moves) ~= "number" then return false end
        if not okPile(t.stock) or not okPile(t.waste) then return false end
        for i = 1, NC do if not okPile(t.cols[i]) then return false end end
        for i = 1, 8 do if t.found[i] ~= nil and not okCard(t.found[i]) then return false end end
        return true
    end
    if okSaved(saved) then
        local ok = pcall(function() restore(saved) end)
        if ok then sel, hist, over = nil, {}, false else deal() end
    else
        deal()
    end
    G = K.game{ title = "Forty Thieves", color = K.rgb(0x1F, 0x5E, 0x3A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New deal", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); sel = nil; over = false
            save(); status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome },
          { text = "Stats", callback = function() K.info(string.format("Deals %d, won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
