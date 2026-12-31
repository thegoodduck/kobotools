-- Canfield: the classic casino patience: a 13-card reserve, foundations from a random base rank, stock dealt by threes
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("canfield")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local draw = st:readSetting("draw", 3)
    -- damaged settings: counts read as 0 (readable ones kept), the draw goes back to three
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    if draw ~= 1 then draw = 3 end
    local reserve, stock, waste, tab, found, base, sel, hist, passes, over, G
    local function red(c) return c.s == 2 or c.s == 3 end
    local function up(r) return r % 13 + 1 end
    local function down(r) return (r - 2) % 13 + 1 end

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        reserve = {}
        for _ = 1, 13 do reserve[#reserve + 1] = table.remove(deck) end
        local first = table.remove(deck)
        base = first.r
        found = { { s = first.s, r = first.r } }
        tab = {}
        for i = 1, 4 do tab[i] = { table.remove(deck) } end
        stock, waste = deck, {}
        sel, hist, passes, over = nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function cp(t) local o = {} for i, c in ipairs(t) do o[i] = c end return o end
    local function snapshot()
        local t = {}
        for i = 1, 4 do t[i] = cp(tab[i]) end
        local f = {}
        for i = 1, 4 do if found[i] then f[i] = { s = found[i].s, r = found[i].r } end end
        return { reserve = cp(reserve), stock = cp(stock), waste = cp(waste), tab = t, found = f, base = base, passes = passes }
    end
    local function restore(s)
        reserve, stock, waste, tab, base, passes = s.reserve, s.stock, s.waste, s.tab, s.base, s.passes or 0
        found = {}
        for i = 1, 4 do if s.found[i] then found[i] = { s = s.found[i].s, r = s.found[i].r } end end
    end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function home()
        local n = 0
        for i = 1, 4 do
            local f = found[i]
            if f then n = n + (f.r - base) % 13 + 1 end
        end
        return n
    end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function foundFor(c)
        for i = 1, 4 do local f = found[i] if f and f.s == c.s and c.r == up(f.r) and (f.r - base) % 13 < 12 then return i end end
        if c.r == base then for i = 1, 4 do if not found[i] then return i end end end
    end
    -- an empty tableau pile takes the top of the reserve at once
    local function refill()
        for i = 1, 4 do
            if #tab[i] == 0 and #reserve > 0 then tab[i][1] = table.remove(reserve) end
        end
    end
    local function checkOver()
        if home() == 52 then
            over = "You win! ★ All 52 cards home"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end

    -- ---------------------------------------------------------------- layout
    -- card size from the board width: stock, waste fan (two 30 px steps) and four foundations in one row
    local CW, CH, ROW2, FAN = 150, 210, 270, 30
    local function lay(w)
        CW = math.min(150, math.floor((w - 40 - 2 * FAN - 16 - 24 - 30) / 6))
        CH = math.floor(CW * 1.4)
        ROW2 = 10 + CH + 50
    end
    local function slots(w)
        lay(w)
        local fx = {}
        for i = 1, 4 do fx[i] = w - 20 - (5 - i) * CW - (4 - i) * 10 end
        local tx = {}
        local x0 = 20 + CW + 60
        local step = math.floor((w - 20 - x0 - CW) / 3)
        for i = 1, 4 do tx[i] = x0 + (i - 1) * step end
        return fx, tx
    end
    local function tabStep(i, h)
        local n = #tab[i]
        local s = 56
        if n > 1 then s = math.min(s, math.floor((h - ROW2 - CH - 10) / (n - 1))) end
        return s
    end
    local function status()
        if over then G.set(over) return end
        G.set(string.format("Base %s · reserve %d · home %d/52 · won %d of %d", ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[base], #reserve, home(), stats.wins, stats.games))
    end
    local SLOT = K.rgb(0x40, 0x80, 0x50)
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local fx, tx = slots(w)
        -- stock and waste (top three fanned)
        if #stock > 0 then K.card(bb, x + 20, y + 10, CW, CH, 1, 1, false)
        else
            K.rbox(bb, x + 20, y + 10, CW, CH, false, K.C.lgreen, 3, 12)
            K.drawText(bb, "↻", 60, x + 20, y + 10, CW, CH, K.C.lgreen, true)
        end
        K.drawText(bb, tostring(#stock), 22, x + 20, y + 10 + CH, CW, 26, K.WHITE, true)
        local nshow = math.min(3, #waste)
        for k = 1, nshow do
            local c = waste[#waste - nshow + k]
            local top = k == nshow
            K.card(bb, x + 20 + CW + 16 + (k - 1) * FAN, y + 10, CW, CH, c.r, c.s, true, top and sel and sel.waste)
        end
        for i = 1, 4 do
            if found[i] then K.card(bb, x + fx[i], y + 10, CW, CH, found[i].r, found[i].s, true)
            else
                K.rbox(bb, x + fx[i], y + 10, CW, CH, false, SLOT, 2, 12)
                K.drawText(bb, ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[base], 40, x + fx[i], y + 10, CW, CH, SLOT, true)
            end
        end
        -- reserve: a face-down pile with its top card up
        if #reserve > 0 then
            if #reserve > 1 then K.card(bb, x + 20 + 6, y + ROW2 + 6, CW, CH, 1, 1, false) end
            local c = reserve[#reserve]
            K.card(bb, x + 20, y + ROW2, CW, CH, c.r, c.s, true, sel and sel.reserve)
        else
            K.rbox(bb, x + 20, y + ROW2, CW, CH, false, SLOT, 2, 12)
        end
        K.drawText(bb, "reserve " .. #reserve, 22, x + 20, y + ROW2 + CH + 8, CW, 26, K.WHITE, true)
        for i = 1, 4 do
            local s = tabStep(i, h)
            if #tab[i] == 0 then K.rbox(bb, x + tx[i], y + ROW2, CW, CH, false, SLOT, 2, 12) end
            for k, c in ipairs(tab[i]) do
                K.card(bb, x + tx[i], y + ROW2 + (k - 1) * s, CW, CH, c.r, c.s, true, sel and sel.tab == i and k >= sel.k)
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function selected()
        if sel.waste then return { waste[#waste] } end
        if sel.reserve then return { reserve[#reserve] } end
        local t = {}
        for k = sel.k, #tab[sel.tab] do t[#t + 1] = tab[sel.tab][k] end
        return t
    end
    local function takeSel(n)
        if sel.waste then table.remove(waste) elseif sel.reserve then table.remove(reserve)
        else for _ = 1, n do table.remove(tab[sel.tab]) end end
    end
    local function moveTo(t)
        local cards = selected()
        if t.found then
            if #cards ~= 1 then return false end
            local f = foundFor(cards[1])
            if not f then return false end
            push(); takeSel(1)
            found[f] = { s = cards[1].s, r = cards[1].r }
        else
            local j = t.tab
            if sel.tab == j then return false end
            local d = tab[j][#tab[j]]
            if d then
                if red(d) == red(cards[1]) or cards[1].r ~= down(d.r) then return false end
            elseif #reserve > 0 then return false end -- (refilled from the reserve at once, so this is rare)
            push(); takeSel(#cards)
            for _, c in ipairs(cards) do table.insert(tab[j], c) end
        end
        refill()
        return true
    end
    local function after() sel = nil; checkOver(); save(); status(); G.redraw() end
    local function where(tx, ty, w)
        local fx, tabx = slots(w)
        if ty < ROW2 - 20 then
            if tx < 20 + CW + 10 then return { stock = true } end
            if tx < fx[1] - 6 then return { waste = true } end
            return { found = true }
        end
        if tx < 20 + CW + 20 then return { reserve = true } end
        for i = 4, 1, -1 do
            if tx >= tabx[i] - 10 then
                local n = #tab[i]
                local s = tabStep(i, G.bh)
                local k = n == 0 and 0 or math.min(n, math.max(1, math.floor((ty - ROW2) / s) + 1))
                return { tab = i, k = k }
            end
        end
    end
    local function tap(tx, ty)
        if over then return end
        local t = where(tx, ty, G.bw)
        if not t then return end
        if t.stock then
            sel = nil
            push()
            if #stock == 0 then
                if #waste == 0 then table.remove(hist) return end
                for k = #waste, 1, -1 do stock[#stock + 1] = waste[k] end
                waste = {}
                passes = passes + 1
            else
                for _ = 1, draw do if #stock > 0 then waste[#waste + 1] = table.remove(stock) end end
            end
            return after()
        end
        if sel then
            local same = (t.waste and sel.waste) or (t.reserve and sel.reserve) or (t.tab and t.tab == sel.tab)
            if same then
                if moveTo({ found = true }) then return after() end
                sel = nil; status(); return G.redraw()
            end
            if t.found or t.tab then
                if moveTo(t.found and { found = true } or { tab = t.tab }) then return after() end
            end
            sel = nil
        end
        if t.waste and #waste > 0 then sel = { waste = true }
        elseif t.reserve and #reserve > 0 then sel = { reserve = true }
        elseif t.tab and t.k > 0 then
            -- a tail moves if it is in order: alternate colours, one lower each
            local col, k = tab[t.tab], t.k
            for j = k, #col - 1 do
                if red(col[j]) == red(col[j + 1]) or col[j + 1].r ~= down(col[j].r) then k = #col break end
            end
            sel = { tab = t.tab, k = k }
        end
        status(); G.redraw()
    end
    local function autoHome()
        if over then return end
        local pushed = false
        local moved = true
        while moved do
            moved = false
            local function try(pile)
                local c = pile[#pile]
                if c and foundFor(c) then
                    if not pushed then push() pushed = true end
                    table.remove(pile)
                    found[foundFor(c)] = { s = c.s, r = c.r }
                    moved = true
                end
            end
            try(reserve); try(waste)
            for i = 1, 4 do try(tab[i]) end
            refill()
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
        if type(t) ~= "table" or type(t.tab) ~= "table" or type(t.found) ~= "table" or not okn(t.base, 1, 13) then return false end
        if not okPile(t.reserve) or not okPile(t.stock) or not okPile(t.waste) then return false end
        if t.passes ~= nil and not okn(t.passes, 0, math.huge) then return false end
        for i = 1, 4 do
            if not okPile(t.tab[i]) then return false end
            if t.found[i] ~= nil and not okCard(t.found[i]) then return false end
        end
        return true
    end
    if okSaved(saved) then
        local ok = pcall(restore, saved)
        if ok then sel, hist, over = nil, {}, false else deal() end
    else deal() end
    G = K.game{ title = "Canfield", color = K.rgb(0x8B, 0x1E, 0x2D), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New deal", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            -- undoing the winning move takes the win back, so winning the deal again counts it once
            if over then stats.wins = math.max(0, stats.wins - 1); st:saveSetting("stats", stats); st:flush() end
            restore(s); sel = nil; over = false
            save(); status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome },
          { text = draw == 3 and "Draw 3" or "Draw 1", callback = function()
            draw = draw == 3 and 1 or 3
            st:saveSetting("draw", draw); st:flush()
            G.buttons[1][4]:setText(draw == 3 and "Draw 3" or "Draw 1", G.buttons[1][4].width)
            K.info(draw == 3 and "Stock dealt three at a time (classic)." or "Stock dealt one at a time (easier).", 2)
          end } } } }
    status(); G.show()
end
