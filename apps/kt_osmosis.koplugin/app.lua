-- Osmosis: four suit rows; a card may join its row only if its rank has already reached the row above
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("osmosis")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local res, rows, rowSuit, stock, waste, base, hist, over, played, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        res = {}
        for i = 1, 4 do res[i] = { table.remove(deck), table.remove(deck), table.remove(deck), table.remove(deck) } end
        local b = table.remove(deck)
        base = b.r
        rows, rowSuit = { { b }, {}, {}, {} }, { b.s }
        stock, waste = deck, {}
        hist, over, played = {}, false, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function copyList(t) local o = {} for k, v in ipairs(t) do o[k] = v end return o end
    local function snapshot()
        local r = {}
        for i = 1, 4 do r[i] = copyList(rows[i]) end
        local rs = {}
        for i = 1, 4 do rs[i] = copyList(res[i]) end
        return { res = rs, rows = r, rowSuit = { rowSuit[1], rowSuit[2], rowSuit[3], rowSuit[4] }, stock = copyList(stock), waste = copyList(waste), base = base, played = played }
    end
    local function restore(s)
        res, rows, stock, waste, base, played = s.res, s.rows, s.stock, s.waste, s.base, s.played
        rowSuit = {}
        for i = 1, 4 do rowSuit[i] = s.rowSuit[i] end
    end
    local function push() hist[#hist + 1] = snapshot() if #hist > 400 then table.remove(hist, 1) end end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function homeCount() return #rows[1] + #rows[2] + #rows[3] + #rows[4] end
    -- where card c can go (row index), or nil
    local function target(c)
        for k = 1, 4 do
            if rowSuit[k] == c.s then
                if k == 1 then return k end
                for _, x in ipairs(rows[k - 1]) do if x.r == c.r then return k end end
                return nil
            end
        end
        -- a new row starts with a card of the first card's rank
        if c.r == base then for k = 2, 4 do if not rowSuit[k] then return k end end end
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("Home %d/52 · stock %d · won %d of %d", homeCount(), #stock, stats.wins, stats.games))
    end
    local function checkOver()
        if homeCount() == 52 then
            over = "You win! ★ Every card home"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end

    -- layout
    local GAP = 10
    local function geom(w, h)
        local fw = math.floor((w - 2 * GAP) / 8.4)  -- foundation card width (13 overlapped in a row)
        local fh = math.floor(fw * 1.4)
        local rowh = fh + 12
        local ftop = 8
        local bw = math.floor((w - GAP * 7) / 6)  -- bottom cards: 4 reserves, stock, waste
        local bh = math.floor(bw * 1.4)
        local btop = h - bh - 40
        return fw, fh, rowh, ftop, bw, bh, btop
    end
    local function rowStep(w, fw) return math.floor((w - 2 * GAP - 60 - fw) / 12) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x5A, 0x4A))
        local fw, fh, rowh, ftop, bw, bh, btop = geom(w, h)
        local step = rowStep(w, fw)
        for k = 1, 4 do
            local ry = y + ftop + (k - 1) * rowh
            local lbl = rowSuit[k] and (K.SUITS and K.SUITS[rowSuit[k]] or ({ "♠", "♥", "♦", "♣" })[rowSuit[k]]) or tostring(k)
            K.drawText(bb, lbl, 34, x + GAP, ry, 50, fh, K.C.lyellow, true)
            if #rows[k] == 0 then K.rbox(bb, x + GAP + 60, ry, fw, fh, false, K.rgb(0x6A, 0x9A, 0x8A), 2, 8) end
            for i, c in ipairs(rows[k]) do K.card(bb, x + GAP + 60 + (i - 1) * step, ry, fw, fh, c.r, c.s, true) end
        end
        local mid = y + ftop + 4 * rowh + 6
        K.drawTextL(bb, "Reserves", 22, x + GAP, mid, K.rgb(0xC8, 0xE0, 0xD8))
        K.drawTextL(bb, "Stock · Waste", 22, x + GAP + 4 * (bw + GAP), mid, K.rgb(0xC8, 0xE0, 0xD8))
        local function playableBox(px, py, c)
            if c and not over and target(c) then K.rbox(bb, px - 4, py - 4, bw + 8, bh + 8, false, K.C.orange, 4, 10) end
        end
        for i = 1, 4 do
            local px = x + GAP + (i - 1) * (bw + GAP)
            local pile = res[i]
            -- the cards under the top one stay face down; their number shows on top
            if #pile == 0 then K.rbox(bb, px, y + btop, bw, bh, false, K.rgb(0x6A, 0x9A, 0x8A), 2, 8)
            else
                if #pile > 1 then K.card(bb, px, y + btop - 16, bw, bh, 1, 1, false) end
                local c = pile[#pile]
                K.card(bb, px, y + btop, bw, bh, c.r, c.s, true)
                playableBox(px, y + btop, c)
                if #pile > 1 then K.drawText(bb, "+" .. (#pile - 1), 22, px, y + btop + bh + 4, bw, 30, K.C.lyellow) end
            end
        end
        local sx = x + GAP + 4 * (bw + GAP)
        if #stock > 0 then
            K.card(bb, sx, y + btop, bw, bh, 1, 1, false)
            K.drawText(bb, tostring(#stock), 24, sx, y + btop + bh + 4, bw, 30, K.C.lyellow)
        else
            K.rbox(bb, sx, y + btop, bw, bh, false, K.rgb(0x6A, 0x9A, 0x8A), 2, 8)
            K.drawText(bb, "↺", math.floor(bw * 0.5), sx, y + btop, bw, bh, K.rgb(0x9A, 0xC8, 0xB8), true)
        end
        local wx = sx + bw + GAP
        -- the top three of the waste, fanned down a little
        local n = #waste
        local first = math.max(1, n - 2)
        for i = first, n do
            local c = waste[i]
            K.card(bb, wx, y + btop - 60 + (i - first) * 30, bw, bh, c.r, c.s, true)
        end
        if n > 0 then playableBox(wx, y + btop - 60 + (n - first) * 30, waste[n]) end
        if over then
            local bx, bw2, bh2 = x + 80, w - 160, 220
            local by = y + math.floor((h - bh2) / 2)
            K.rbox(bb, bx, by, bw2, bh2, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, over, 34, bx, by + 30, bw2, 60, homeCount() == 52 and K.C.green or K.C.red, true)
            K.drawText(bb, string.format("%d of 52 home · won %d of %d", homeCount(), stats.wins, stats.games), 26, bx, by + 110, bw2, 40, K.DARK)
            K.drawText(bb, "New for another deal", 24, bx, by + 160, bw2, 40, K.C.blue)
        end
    end
    local function after(c, k)
        rows[k][#rows[k] + 1] = c
        if not rowSuit[k] then rowSuit[k] = c.s end
        played = true
        checkOver(); save(); status(); G.redraw(over and true)
    end
    local function tap(tx, ty)
        if over then return end
        local fw, fh, rowh, ftop, bw, bh, btop = geom(G.bw, G.bh)
        if ty < btop - 70 then return end
        local col = math.floor((tx - GAP) / (bw + GAP)) + 1
        if col >= 1 and col <= 4 then
            local pile = res[col]
            local c = pile[#pile]
            if not c then return end
            local k = target(c)
            if not k then return status("That card can't go up yet") end
            push(); table.remove(pile)
            return after(c, k)
        elseif col == 5 then
            push()
            if #stock == 0 then
                if #waste == 0 then table.remove(hist) return end
                -- a whole pass with nothing played: the deal is stuck
                if not played then
                    table.remove(hist)
                    local any = false
                    for i = 1, 4 do local p = res[i] if p[#p] and target(p[#p]) then any = true end end
                    if waste[#waste] and target(waste[#waste]) then any = true end
                    if not any then
                        over = "Stuck: a whole pass with no play"
                        save(); status(); return G.redraw(true)
                    end
                    push()
                end
                for i = #waste, 1, -1 do stock[#stock + 1] = waste[i] end
                waste = {}
                played = false
            else
                for _ = 1, 3 do if #stock > 0 then waste[#waste + 1] = table.remove(stock) end end
            end
            save(); status(); return G.redraw()
        elseif col == 6 then
            local c = waste[#waste]
            if not c then return end
            local k = target(c)
            if not k then return status("That card can't go up yet") end
            push(); table.remove(waste)
            return after(c, k)
        end
    end
    local saved = st:readSetting("game")
    local ok = false
    if type(saved) == "table" and type(saved.rows) == "table" and type(saved.res) == "table" and type(saved.stock) == "table" then
        ok = pcall(restore, saved)
    end
    if ok then hist, over = {}, false else deal() end
    G = K.game{ title = "Osmosis", color = K.rgb(0x2A, 0x5A, 0x4A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
              local s = table.remove(hist)
              if not s then return end
              if homeCount() == 52 then stats.wins = math.max(0, stats.wins - 1); st:saveSetting("stats", stats) end
              restore(s); over = false; save(); status(); G.redraw()
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d · won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
