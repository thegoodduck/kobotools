-- President: The climbing card game: beat the last play with a higher set, be first out, swap cards by rank. You vs 3
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("president")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local GOAL = 15
    local NAMES = { "You", "West", "North", "East" }
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local TITLES = { "President", "Vice-President", "Vice-Scum", "Scum" }
    local POINTS = { 3, 2, 1, 0 }
    -- power: 3 lowest … K, A, 2 highest
    local function pw(c) return (c.r + 10) % 13 end
    local hands, cur, lastBy, passed, turn, phase, order, roles, scores, roundNo, msg, swapNote, sel, G
    local closed = false
    local gen = 0
    local function sortHand(h) table.sort(h, function(a, b) if pw(a) ~= pw(b) then return pw(a) < pw(b) end return a.s < b.s end) end
    local function isOut(p) for _, q in ipairs(order) do if q == p then return true end end return false end
    local function active() local n = 0 for p = 1, 4 do if not isOut(p) then n = n + 1 end end return n end
    local function groups(p) -- rank power -> list of hand indexes
        local g = {}
        for i, c in ipairs(hands[p]) do local k = pw(c) g[k] = g[k] or {} table.insert(g[k], i) end
        return g
    end
    local function names(cards) local t = {} for _, c in ipairs(cards) do t[#t + 1] = RN[c.r] .. SUITCH[c.s] end return table.concat(t, " ") end
    local function deal()
        gen = gen + 1
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        hands = { {}, {}, {}, {} }
        for i, c in ipairs(d) do table.insert(hands[(i - 1) % 4 + 1], c) end
        for p = 1, 4 do sortHand(hands[p]) end
        swapNote = nil
        if roles then
            -- the Scum gives the President their 2 best cards and gets back 2 worst; Vice-Scum and VP swap 1
            local function give(from, to, n, best)
                local moved = {}
                for _ = 1, n do
                    local i = best and #hands[from] or 1
                    local c = table.remove(hands[from], i)
                    moved[#moved + 1] = c
                    table.insert(hands[to], c)
                end
                sortHand(hands[from]); sortHand(hands[to])
                return moved
            end
            local pres, vp, vs, scum = roles[1], roles[2], roles[3], roles[4]
            local a = give(scum, pres, 2, true)
            local b = give(pres, scum, 2, false)
            local c = give(vs, vp, 1, true)
            local e = give(vp, vs, 1, false)
            local function who(p) return p == 1 and "you" or NAMES[p] end
            local lines = {}
            lines[#lines + 1] = string.format("%s (Scum) gives %s to %s (President)", who(scum), names(a), who(pres))
            lines[#lines + 1] = string.format("%s (President) gives back %s", who(pres), names(b))
            lines[#lines + 1] = string.format("%s (Vice-Scum) gives %s to %s (VP)", who(vs), names(c), who(vp))
            lines[#lines + 1] = string.format("%s (VP) gives back %s", who(vp), names(e))
            swapNote = lines
            turn = scum
        else
            for p = 1, 4 do for _, c in ipairs(hands[p]) do if c.r == 3 and c.s == 4 then turn = p end end end -- 3♣ starts
        end
        cur, lastBy, passed, order, sel, msg = nil, nil, {}, {}, {}, nil
        phase = swapNote and "swap" or "play"
    end

    -- ---------------------------------------------------------------- computer players
    local function cpuPick(p)
        local g = groups(p)
        local n = #hands[p]
        if not cur then
            -- lead the lowest rank, the whole set
            for k = 0, 12 do if g[k] then return g[k] end end
        end
        local best
        for k = cur.p + 1, 12 do
            local list = g[k]
            if list and #list >= cur.n then
                local cost = k + (#list > cur.n and 4 or 0) + (k >= 11 and (n > 5 and 12 or 0) or 0)
                if not best or cost < best.cost then best = { cost = cost, k = k } end
            end
        end
        if not best then return nil end
        -- don't throw a 2 on a low trick early on
        if best.k == 12 and n > 4 and cur.p < 8 and math.random() < 0.7 then return nil end
        local pick = {}
        for i = 1, cur.n do pick[i] = g[best.k][i] end
        return pick
    end

    -- ---------------------------------------------------------------- flow
    local advance
    local function status()
        G.set(string.format("Round %d · you %d  W %d  N %d  E %d · to %d points", roundNo, scores[1], scores[2], scores[3], scores[4], GOAL))
    end
    local function nextActive(p)
        for i = 1, 4 do
            local q = (p + i - 1) % 4 + 1
            if not isOut(q) and not passed[q] then return q end
        end
    end
    local function endRound()
        for p = 1, 4 do if not isOut(p) then order[#order + 1] = p end end
        roles = { order[1], order[2], order[3], order[4] }
        for i, p in ipairs(order) do scores[p] = scores[p] + POINTS[i] end
        local top = 0
        for p = 1, 4 do top = math.max(top, scores[p]) end
        phase = "done"
        if top >= GOAL then
            local best = {}
            for p = 1, 4 do if scores[p] == top then best[#best + 1] = p end end
            phase = "over"
            stats.games = stats.games + 1
            if best[1] == 1 then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
    end
    -- the trick is won when everyone else has passed: the last player to play leads again
    local function trickWon()
        local leader = lastBy
        msg = (leader == 1 and "Everyone passed — your lead" or ("Everyone passed — " .. NAMES[leader] .. " leads"))
        cur, passed = nil, {}
        if isOut(leader) then leader = nextActive(leader) end
        turn = leader
    end
    local function afterMove(p)
        if #hands[p] == 0 and not isOut(p) then
            order[#order + 1] = p
            msg = (p == 1 and "You are" or (NAMES[p] .. " is")) .. " out — " .. TITLES[#order]
            if active() <= 1 then endRound(); status(); G.redraw(); return end
        end
        -- who's next: the next player who hasn't passed or finished; if nobody, the trick is over
        local q = nextActive(p)
        local others = 0
        for r = 1, 4 do if r ~= lastBy and not isOut(r) and not passed[r] then others = others + 1 end end
        if others == 0 or not q then trickWon() else turn = q end
        advance()
    end
    local function play(p, idx)
        if not idx then
            passed[p] = true
            msg = (p == 1 and "You pass" or (NAMES[p] .. " passes"))
            return afterMove(p)
        end
        table.sort(idx, function(a, b) return a > b end)
        local cards = {}
        for _, i in ipairs(idx) do table.insert(cards, 1, table.remove(hands[p], i)) end
        cur = { n = #cards, p = pw(cards[1]), cards = cards, by = p }
        lastBy = p
        msg = nil
        afterMove(p)
    end
    advance = function()
        status(); G.redraw()
        if closed or phase ~= "play" or turn == 1 then return end
        local g = gen
        UIManager:scheduleIn(1.1, function()
            if closed or g ~= gen or phase ~= "play" or turn == 1 then return end
            play(turn, cpuPick(turn))
        end)
    end

    -- ---------------------------------------------------------------- drawing
    local function handLayout(w, h)
        local n = #hands[1]
        local per = n > 7 and math.ceil(n / 2) or math.max(n, 1)
        local cw = math.min(150, math.floor((w - 8) / per) - 4)
        local ch = math.floor(cw * 1.4)
        local rows = n > 7 and 2 or 1
        local rowoff = math.floor(ch * 0.55)
        local top = h - 10 - ch - (rows - 1) * rowoff
        local pos = {}
        for i = 1, n do
            local r = (i <= per) and 0 or 1
            local k = (r == 0) and (i - 1) or (i - 1 - per)
            local inrow = (r == 0) and math.min(per, n) or (n - per)
            local step = inrow > 1 and math.min(cw + 6, math.floor((w - cw) / (inrow - 1))) or cw
            local x0 = math.floor((w - (step * (inrow - 1) + cw)) / 2)
            pos[i] = { x = x0 + k * step, y = top + r * rowoff }
        end
        return cw, ch, pos, h - 10 - 210 - 115
    end
    local function buttons(w, htop)
        local y = htop - 150
        return { play = { x = 30, y = y, w = math.floor(w / 2) - 45, h = 90 }, pass = { x = math.floor(w / 2) + 15, y = y, w = math.floor(w / 2) - 45, h = 90 } }
    end
    local function selection()
        local idx, rank = {}, nil
        for i in pairs(sel) do
            idx[#idx + 1] = i
            local k = pw(hands[1][i])
            if rank and rank ~= k then return nil, "Pick cards of one rank" end
            rank = k
        end
        if #idx == 0 then return nil end
        if cur then
            if #idx ~= cur.n then return nil, "Play " .. cur.n .. " card" .. (cur.n == 1 and "" or "s") end
            if rank <= cur.p then return nil, "Must beat the cards on the table" end
        end
        return idx
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        for i, p in ipairs({ 2, 3, 4 }) do
            local lx = x + 10 + (i - 1) * math.floor((w - 20) / 3)
            local lw = math.floor((w - 20) / 3) - 10
            local on = turn == p and phase == "play"
            K.rbox(bb, lx, y + 10, lw, 110, on and K.C.lyellow or K.rgb(0x1E, 0x5A, 0x3C), false, nil, 16)
            K.drawText(bb, NAMES[p], 28, lx, y + 12, lw, 40, on and K.BLACK or K.WHITE, true)
            local sub
            if isOut(p) then
                for k, q in ipairs(order) do if q == p then sub = TITLES[k] end end
            else
                sub = #hands[p] .. " cards" .. (passed[p] and " · passed" or "")
            end
            K.drawText(bb, sub, 24, lx, y + 52, lw, 34, on and K.BLACK or K.C.lyellow)
            if roles and phase ~= "done" and phase ~= "over" then
                for k, q in ipairs(roles) do if q == p then K.drawText(bb, "was " .. TITLES[k], 20, lx, y + 84, lw, 30, on and K.DARK or K.C.lgreen) end end
            end
        end
        -- the cards to beat
        if cur then
            local cw, ch = 140, 196
            local n = #cur.cards
            local cx = math.floor(w / 2 - (n * (cw + 12) - 12) / 2)
            for i, c in ipairs(cur.cards) do K.card(bb, x + cx + (i - 1) * (cw + 12), y + 200, cw, ch, c.r, c.s, true) end
            K.drawText(bb, (cur.by == 1 and "You" or NAMES[cur.by]) .. " played", 26, x, y + 150, w, 40, K.WHITE, true)
        else
            K.drawText(bb, "Empty table: lead any card, pair, triple or four", 26, x, y + 270, w, 40, K.C.lgreen, true)
        end
        local hcw, hch, hpos, htop = handLayout(w, h)
        local mine = phase == "play" and turn == 1
        local _, why = selection()
        local text = msg or ""
        if mine then text = why or (msg and (msg .. " · ") or "") .. (cur and ("Beat it with " .. cur.n .. " higher, or pass") or "Your lead") end
        K.drawText(bb, text, 26, x, y + htop - 46, w, 40, K.C.lyellow, true)
        if mine then
            local B = buttons(w, htop)
            local ok = selection()
            K.rbox(bb, x + B.play.x, y + B.play.y, B.play.w, B.play.h, ok and K.C.lyellow or K.rgb(0x5E, 0x8E, 0x6E), K.BLACK, 3, 20)
            K.drawText(bb, "Play", 34, x + B.play.x, y + B.play.y, B.play.w, B.play.h, K.BLACK, true)
            if cur then
                K.rbox(bb, x + B.pass.x, y + B.pass.y, B.pass.w, B.pass.h, K.WHITE, K.BLACK, 3, 20)
                K.drawText(bb, "Pass", 34, x + B.pass.x, y + B.pass.y, B.pass.w, B.pass.h, K.BLACK, true)
            end
        end
        for i, c in ipairs(hands[1]) do
            K.card(bb, x + hpos[i].x, y + hpos[i].y - (sel[i] and 34 or 0), hcw, hch, c.r, c.s, true, sel[i] or false)
        end
        if isOut(1) and phase == "play" then K.drawText(bb, "You're out — watching the rest", 30, x, y + h - 200, w, 44, K.WHITE, true) end
        local function panel(title, lines, foot, col)
            local bw, lh = w - 100, 44
            local bh = 120 + #lines * lh + 80
            local bx, by = x + 50, y + 140
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, title, 38, bx, by + 16, bw, 60, col or K.BLACK, true)
            for k, l in ipairs(lines) do K.drawText(bb, l, 25, bx + 20, by + 96 + (k - 1) * lh, bw - 40, lh, K.DARK) end
            K.drawText(bb, foot, 26, bx, by + bh - 66, bw, 44, K.C.blue, true)
        end
        if phase == "swap" then panel("Card swap", swapNote, "Tap to start the round", K.BLACK) end
        if phase == "done" or phase == "over" then
            local lines = {}
            for k, p in ipairs(order) do lines[#lines + 1] = string.format("%d. %s — %s  (+%d, total %d)", k, NAMES[p], TITLES[k], POINTS[k], scores[p]) end
            local top = 0
            for p = 1, 4 do top = math.max(top, scores[p]) end
            local title = phase == "over" and (scores[1] == top and "You win the game!" or "Game over")
                or (order[1] == 1 and "You're the President!" or (NAMES[order[1]] .. " is President"))
            panel(title, lines, phase == "over" and "Tap for a new game" or "Tap to deal the next round", (order[1] == 1) and K.C.green or K.BLACK)
        end
    end
    local newGame
    local function tap(tx, ty)
        if phase == "swap" then phase = "play"; advance(); return end
        if phase == "done" then roundNo = roundNo + 1; deal(); advance(); return end
        if phase == "over" then newGame(); return end
        if phase ~= "play" or turn ~= 1 then return end
        local hcw, hch, hpos, htop = handLayout(G.bw, G.bh)
        local B = buttons(G.bw, htop)
        local function inside(b) return tx >= b.x and tx < b.x + b.w and ty >= b.y and ty < b.y + b.h end
        if inside(B.play) then
            local idx = selection()
            if idx then sel = {}; play(1, idx) end
            return
        end
        if cur and inside(B.pass) then sel = {}; play(1, nil); return end
        for i = #hands[1], 1, -1 do
            local p = hpos[i]
            if tx >= p.x and tx < p.x + hcw and ty >= p.y - 34 and ty < p.y + hch then
                if sel[i] then sel[i] = nil
                else
                    -- tapping a different rank starts a new selection
                    for j in pairs(sel) do if pw(hands[1][j]) ~= pw(hands[1][i]) then sel = {} break end end
                    sel[i] = true
                end
                G.redraw()
                return
            end
        end
    end
    newGame = function()
        scores, roundNo, roles = { 0, 0, 0, 0 }, 1, nil
        deal(); advance()
    end
    scores, roundNo = { 0, 0, 0, 0 }, 1
    deal()
    G = K.game{ title = "President", color = K.rgb(0xA0, 0x7A, 0x10), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function() newGame() end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    advance(); G.show()
end
