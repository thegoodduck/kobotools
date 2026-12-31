-- Scopa: The Italian fishing card game: capture table cards by rank or by sum, sweep the table for a scopa. First to 11
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("scopa")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    local GOAL = 11
    local COINS = 3 -- ♦ stands in for denari (coins)
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local RANKS = { 1, 2, 3, 4, 5, 6, 7, 11, 12, 13 }
    local RNAME = { [1] = "A", [11] = "J", [12] = "Q", [13] = "K" }
    local PRIM = { [7] = 21, [6] = 18, [1] = 16, [5] = 15, [4] = 14, [3] = 13, [2] = 12, [11] = 10, [12] = 10, [13] = 10 }
    -- players: 1 you, 2 computer
    local deck, hands, tbl, piles, scope, scores, turn, dealer, lastCap, phase, msg, pending, result, G
    local closed = false
    local function v(c) return c.r <= 7 and c.r or c.r - 3 end
    local function cname(c) return (RNAME[c.r] or tostring(c.r)) .. SUITCH[c.s] end
    local function names(list) local t = {} for _, c in ipairs(list) do t[#t + 1] = cname(c) end return table.concat(t, " + ") end

    -- ways card c can capture from the table: a single equal card if there is one (it must be taken), else sums
    local function captures(c, t)
        local out = {}
        for i, x in ipairs(t) do if v(x) == v(c) then out[#out + 1] = { i } end end
        if #out > 0 then return out end
        local n = #t
        if n > 12 then n = 12 end
        for mask = 1, 2 ^ n - 1 do
            local sum, idx, m = 0, {}, mask
            for i = 1, n do
                if m % 2 == 1 then sum = sum + v(t[i]); idx[#idx + 1] = i end
                m = math.floor(m / 2)
            end
            if sum == v(c) and #idx >= 2 then out[#out + 1] = idx end
        end
        return out
    end
    local function newDeck()
        deck = {}
        for s = 1, 4 do for _, r in ipairs(RANKS) do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
    end
    local function deal3()
        for _ = 1, 3 do for p = 1, 2 do hands[p][#hands[p] + 1] = table.remove(deck) end end
        table.sort(hands[1], function(a, b) return v(a) < v(b) or (v(a) == v(b) and a.s < b.s) end)
    end
    local advance
    local function startRound()
        newDeck()
        hands, tbl, piles, scope = { {}, {} }, {}, { {}, {} }, { 0, 0 }
        dealer = dealer % 2 + 1
        deal3()
        for _ = 1, 4 do tbl[#tbl + 1] = table.remove(deck) end
        turn = dealer % 2 + 1
        lastCap, phase, msg, pending, result = nil, "play", nil, nil, nil
    end

    -- ---------------------------------------------------------------- scoring
    local function primiera(pile)
        local best = { 0, 0, 0, 0 }
        for _, c in ipairs(pile) do best[c.s] = math.max(best[c.s], PRIM[c.r]) end
        local sum = 0
        for s = 1, 4 do if best[s] == 0 then return nil end sum = sum + best[s] end
        return sum
    end
    local function scoreRound()
        local rows = {}
        local pts = { 0, 0 }
        local function cmp(label, a, b, show)
            local w = (a or -1) > (b or -1) and 1 or ((b or -1) > (a or -1) and 2 or nil)
            if w then pts[w] = pts[w] + 1 end
            rows[#rows + 1] = { label, show and show(a) or tostring(a or "—"), show and show(b) or tostring(b or "—"), w }
        end
        local coins, sette = { 0, 0 }, { 0, 0 }
        for p = 1, 2 do
            for _, c in ipairs(piles[p]) do
                if c.s == COINS then coins[p] = coins[p] + 1; if c.r == 7 then sette[p] = 1 end end
            end
        end
        cmp("Cards", #piles[1], #piles[2])
        cmp("Coins ♦", coins[1], coins[2])
        cmp("Settebello 7♦", sette[1], sette[2], function(x) return x == 1 and "✓" or "" end)
        cmp("Primiera", primiera(piles[1]), primiera(piles[2]))
        rows[#rows + 1] = { "Scope", tostring(scope[1]), tostring(scope[2]), nil }
        pts[1], pts[2] = pts[1] + scope[1], pts[2] + scope[2]
        scores[1], scores[2] = scores[1] + pts[1], scores[2] + pts[2]
        result = { rows = rows, pts = pts }
        if (scores[1] >= GOAL or scores[2] >= GOAL) and scores[1] ~= scores[2] then
            result.over = scores[1] > scores[2] and 1 or 2
            stats.games = stats.games + 1
            if result.over == 1 then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
        phase = "done"
    end

    -- ---------------------------------------------------------------- computer
    local function moveValue(p, c, take, table_after)
        local val = 0
        local function worth(x)
            local w = 1
            if x.s == COINS then w = w + 1.2 end
            if x.s == COINS and x.r == 7 then w = w + 8 end
            if x.r == 7 then w = w + 2.5 elseif x.r == 6 then w = w + 1 elseif x.r == 1 then w = w + 0.6 end
            return w
        end
        if take then
            val = val + worth(c)
            for _, i in ipairs(take) do val = val + worth(tbl[i]) end
            if #table_after == 0 and (#deck > 0 or #hands[1] + #hands[2] > 1) then val = val + 12 end
        else
            val = val - worth(c) * 0.8 -- leaving it for the opponent
        end
        -- don't leave a sweepable table: the opponent sweeps if the table adds up to one card (1..10)
        local sum = 0
        for _, x in ipairs(table_after) do sum = sum + v(x) end
        if #table_after > 0 and sum <= 10 then val = val - (#table_after == 1 and 5 or 4) end
        -- don't leave a 7 lying around
        for _, x in ipairs(table_after) do if x.r == 7 then val = val - (x.s == COINS and 6 or 2) end end
        return val
    end
    local function without(t, idx)
        local skip, out = {}, {}
        for _, i in ipairs(idx or {}) do skip[i] = true end
        for i, x in ipairs(t) do if not skip[i] then out[#out + 1] = x end end
        return out
    end
    local function cpuChoose()
        local best, bv
        for hi, c in ipairs(hands[2]) do
            local caps = captures(c, tbl)
            if #caps == 0 then
                local after = without(tbl)
                after[#after + 1] = c
                local val = moveValue(2, c, nil, after)
                if not bv or val > bv then best, bv = { hi, nil }, val end
            else
                for _, take in ipairs(caps) do
                    local val = moveValue(2, c, take, without(tbl, take))
                    if not bv or val > bv then best, bv = { hi, take }, val end
                end
            end
        end
        return best[1], best[2]
    end

    -- ---------------------------------------------------------------- flow
    local function status()
        G.set(string.format("You %d  ·  Computer %d  ·  to %d  ·  deck %d", scores[1], scores[2], GOAL, #deck))
    end
    local function finishPlay()
        local pd = pending
        pending = nil
        local p, c, take = pd.p, pd.c, pd.take
        if take then
            local got = { c }
            for _, i in ipairs(take) do got[#got + 1] = tbl[i] end
            tbl = without(tbl, take)
            for _, x in ipairs(got) do piles[p][#piles[p] + 1] = x end
            lastCap = p
            local lastPlay = #deck == 0 and #hands[1] == 0 and #hands[2] == 0
            if #tbl == 0 and not lastPlay then
                scope[p] = scope[p] + 1
                msg = (p == 1 and "Scopa! You sweep the table" or "Scopa! The computer sweeps the table")
            end
        else
            tbl[#tbl + 1] = c
        end
        turn = p % 2 + 1
        if #hands[1] == 0 and #hands[2] == 0 then
            if #deck > 0 then deal3()
            else
                if #tbl > 0 and lastCap then
                    for _, x in ipairs(tbl) do piles[lastCap][#piles[lastCap] + 1] = x end
                    msg = (lastCap == 1 and "You take" or "The computer takes") .. " the last " .. #tbl .. " table card" .. (#tbl == 1 and "" or "s")
                    tbl = {}
                end
                scoreRound()
            end
        end
        advance()
    end
    local function playCard(p, hi, take)
        local c = table.remove(hands[p], hi)
        pending = { p = p, c = c, take = take }
        local who = p == 1 and "You" or "Computer"
        msg = take and string.format("%s: %s takes %s", who, cname(c), names((function() local t = {} for _, i in ipairs(take) do t[#t + 1] = tbl[i] end return t end)()))
            or string.format("%s: %s goes on the table", who, cname(c))
        status(); G.redraw()
        UIManager:scheduleIn(p == 1 and 1 or 2, function() if not closed and pending then finishPlay() end end)
    end
    advance = function()
        status(); G.redraw()
        if closed or phase ~= "play" or turn ~= 2 or pending then return end
        UIManager:scheduleIn(1, function()
            if closed or phase ~= "play" or turn ~= 2 or pending then return end
            local hi, take = cpuChoose()
            playCard(2, hi, take)
        end)
    end

    -- ---------------------------------------------------------------- drawing
    local function tableLayout(w)
        local n = #tbl + ((pending and not pending.take) and 1 or 0)
        local per = 5
        local cw = 150
        if n > 10 then per = math.ceil(n / 2); cw = math.min(150, math.floor((w - 20) / per) - 10) end
        local ch = math.floor(cw * 1.4)
        local pos = {}
        local rows = math.max(1, math.ceil(n / per))
        local y0 = 250 + math.floor((2 - rows) * (ch + 16) / 2)
        for i = 1, n do
            local r, k = math.floor((i - 1) / per), (i - 1) % per
            local inrow = math.min(per, n - r * per)
            local x0 = math.floor((w - (inrow * cw + (inrow - 1) * 14)) / 2)
            pos[i] = { x = x0 + k * (cw + 14), y = y0 + r * (ch + 16) }
        end
        return cw, ch, pos
    end
    local function handLayout(w, h)
        local cw, ch = 190, 266
        local n = #hands[1]
        local pos = {}
        local x0 = math.floor((w - (n * cw + (n - 1) * 24)) / 2)
        for i = 1, n do pos[i] = { x = x0 + (i - 1) * (cw + 24), y = h - ch - 14 } end
        return cw, ch, pos
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        -- computer: hand backs and its pile
        local bw2 = 96
        for i = 1, #hands[2] do K.card(bb, x + math.floor(w / 2) - 170 + (i - 1) * 116, y + 14, bw2, math.floor(bw2 * 1.4), 1, 1, false) end
        K.drawText(bb, string.format("Computer  ·  %d cards  ·  scope %d", #piles[2], scope[2]), 24, x, y + 160, w, 34, K.WHITE, true)
        -- table
        local tcw, tch, tpos = tableLayout(w)
        local takeSet = {}
        if pending and pending.take then for _, i in ipairs(pending.take) do takeSet[i] = true end end
        for i, c in ipairs(tbl) do
            local p = tpos[i]
            K.card(bb, x + p.x, y + p.y, tcw, tch, c.r, c.s, true, takeSet[i] or false)
        end
        if #tbl == 0 and not pending then K.drawText(bb, "The table is empty", 28, x, y + 380, w, 40, K.C.lgreen, true) end
        if pending then
            -- the card being played, raised next to the table (or onto it when it doesn't capture)
            local px, py
            if pending.take then local p = tpos[pending.take[1]] px, py = p.x + 34, p.y + 40 -- laid on the first card it takes
            else local p = tpos[#tbl + 1] px, py = p.x, p.y end
            K.card(bb, x + px, y + py, tcw, tch, pending.c.r, pending.c.s, true, true)
        end
        -- your side
        local hcw, hch, hpos = handLayout(w, h)
        local text = phase == "done" and "" or msg or ((phase == "play" and turn == 1 and not pending) and "Your turn — tap a card to play it" or "")
        K.drawText(bb, text, 28, x, y + h - hch - 110, w, 40, K.C.lyellow, true)
        K.drawText(bb, string.format("You  ·  %d cards  ·  scope %d", #piles[1], scope[1]), 24, x, y + h - hch - 64, w, 34, K.WHITE, true)
        for i, c in ipairs(hands[1]) do
            local can = phase == "play" and turn == 1 and not pending and #captures(c, tbl) > 0
            K.card(bb, x + hpos[i].x, y + hpos[i].y - (can and 24 or 0), hcw, hch, c.r, c.s, true)
        end
        if phase == "done" and result then
            local bw, lh = w - 100, 50
            local bh = 140 + (#result.rows + 1) * lh + 80 + (msg and 44 or 0)
            local bx, by = x + 50, y + math.max(30, math.floor((h - bh) / 2) - 60)
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            local title = result.over and (result.over == 1 and "You win the game!" or "The computer wins the game") or "Round over"
            K.drawText(bb, title, 40, bx, by + 18, bw, 60, result.over and K.C.red or K.BLACK, true)
            local c1, c2, c3 = bx + 40, bx + math.floor(bw * 0.55), bx + math.floor(bw * 0.78)
            K.drawTextL(bb, "You", 26, c2, by + 96, K.BLACK, true)
            K.drawTextL(bb, "Computer", 26, c3, by + 96, K.BLACK, true)
            for k, r in ipairs(result.rows) do
                local ry = by + 96 + k * lh
                K.drawTextL(bb, r[1], 28, c1, ry, K.BLACK)
                K.drawTextL(bb, r[2] .. (r[4] == 1 and "  ●" or ""), 28, c2, ry, r[4] == 1 and K.C.green or K.DARK, r[4] == 1)
                K.drawTextL(bb, r[3] .. (r[4] == 2 and "  ●" or ""), 28, c3, ry, r[4] == 2 and K.C.green or K.DARK, r[4] == 2)
            end
            local ry = by + 96 + (#result.rows + 1) * lh
            K.drawTextL(bb, "Points this round", 28, c1, ry, K.BLACK, true)
            K.drawTextL(bb, "+" .. result.pts[1], 28, c2, ry, K.BLACK, true)
            K.drawTextL(bb, "+" .. result.pts[2], 28, c3, ry, K.BLACK, true)
            if msg then K.drawText(bb, msg, 24, bx, by + bh - 106, bw, 36, K.DARK) end
            K.drawText(bb, result.over and "Tap for a new game" or string.format("Score %d – %d · tap for the next round", scores[1], scores[2]), 26,
                bx, by + bh - 66, bw, 44, K.C.blue, true)
        end
    end
    local newGame
    local function tap(tx, ty)
        if phase == "done" then
            if result and result.over then newGame() else startRound(); advance() end
            return
        end
        if turn ~= 1 or pending then return end
        local hcw, hch, hpos = handLayout(G.bw, G.bh)
        -- a tap anywhere in the hand row picks the nearest card
        local hit, hd
        for i, p in ipairs(hpos) do
            local d = math.abs(tx - (p.x + hcw / 2))
            if ty >= p.y - 40 and ty < p.y + hch and (not hd or d < hd) then hit, hd = i, d end
        end
        for i, p in ipairs(hpos) do
            if i == hit then
                local c = hands[1][i]
                local caps = captures(c, tbl)
                if #caps <= 1 then msg = nil; playCard(1, i, caps[1]); return end
                local opts = {}
                for _, take in ipairs(caps) do
                    local t = {}
                    for _, j in ipairs(take) do t[#t + 1] = tbl[j] end
                    opts[#opts + 1] = "Take " .. names(t)
                end
                K.choose(cname(c) .. ": which cards?", opts, function(k)
                    if turn == 1 and not pending and hands[1][i] == c then msg = nil; playCard(1, i, caps[k]) end
                end)
                return
            end
        end
    end
    newGame = function()
        scores, dealer = { 0, 0 }, math.random(2) - 1
        startRound(); advance()
    end
    scores, dealer = { 0, 0 }, math.random(2) - 1
    startRound()
    G = K.game{ keep = { app = "scopa",
            get = function()
                if closed or turn ~= 1 or pending or phase ~= "play" then return false end
                return { deck = deck, hands = hands, tbl = tbl, piles = piles, scope = scope, scores = scores, dealer = dealer, lastCap = lastCap }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 2 or type(t.piles) ~= "table" or type(t.deck) ~= "table" then return false end
                -- a damaged saved game is dropped for a new one: check it all before anything is restored
                local function okn(x, lo, hi) return type(x) == "number" and x % 1 == 0 and x >= lo and x <= hi end
                local function okPile(p)
                    if type(p) ~= "table" then return false end
                    for _, c in ipairs(p) do if type(c) ~= "table" or not PRIM[c.r] or not okn(c.s, 1, 4) then return false end end
                    return true
                end
                if not okPile(t.deck) or (t.tbl ~= nil and not okPile(t.tbl)) then return false end
                if (t.scope ~= nil and type(t.scope) ~= "table") or (t.scores ~= nil and type(t.scores) ~= "table") then return false end
                for p = 1, 2 do
                    if not okPile(t.hands[p]) or not okPile(t.piles[p]) then return false end
                    if t.scope and not okn(t.scope[p], 0, 40) then return false end
                    if t.scores and type(t.scores[p]) ~= "number" then return false end
                end
                if #t.hands[1] == 0 or (t.dealer ~= nil and not okn(t.dealer, 0, 2)) or (t.lastCap ~= nil and not okn(t.lastCap, 1, 2)) then return false end
                deck, hands, tbl, piles = t.deck, t.hands, t.tbl or {}, t.piles
                scope, scores = t.scope or { 0, 0 }, t.scores or { 0, 0 }
                dealer, lastCap = tonumber(t.dealer) or 1, tonumber(t.lastCap)
                turn, phase, pending, result = 1, "play", nil, nil
                msg = "Game resumed — your turn"
            end },
        title = "Scopa", color = K.rgb(0x1F, 0x6F, 0x8B), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function() if pending then return end newGame() end },
          { text = "Captured", callback = function()
            local function pile(p)
                local by = { {}, {}, {}, {} }
                for _, c in ipairs(piles[p]) do table.insert(by[c.s], cname(c)) end
                local t = {}
                for s = 1, 4 do t[#t + 1] = (#by[s] > 0) and table.concat(by[s], " ") or (SUITCH[s] .. " none") end
                return table.concat(t, "\n")
            end
            K.viewer("Captured cards", "You (" .. #piles[1] .. "):\n" .. pile(1) .. "\n\nComputer (" .. #piles[2] .. "):\n" .. pile(2))
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    advance(); G.show()
end
