-- Écarté: the 32-card French duel. Five cards each, ask to exchange or play, take three tricks of five
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("ecarte")
    local stats = st:readSetting("stats", { won = 0, lost = 0 })
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local SUITNAME = { "spades", "hearts", "diamonds", "clubs" }
    local RN = { [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
    local GOAL = 5
    local score = st:readSetting("score") or { 0, 0 }
    local dealer = st:readSetting("dealer") or math.random(2)
    local hands, talon, up, trump, phase, tk, trick, leader, msg, sel
    local proposedEver, refused, playedOut, known, void, gen
    local closed = false
    local G
    local function cname(c) return (RN[c.r] or tostring(c.r)) .. SUITCH[c.s] end
    local function elder() return 3 - dealer end
    local function save() st:saveSetting("score", score); st:saveSetting("dealer", dealer); st:saveSetting("stats", stats); st:flush() end
    local function sortHand(h)
        table.sort(h, function(a, b)
            if a.s ~= b.s then
                if (a.s == trump) ~= (b.s == trump) then return b.s == trump end
                return a.s < b.s
            end
            return R.PW[a.r] < R.PW[b.r]
        end)
    end
    local function remember(c) known[R.key(c)] = true end
    -- what the computer can't see: the deck minus its hand, the turn-up, its own discards and played cards
    local function pool()
        local seen = {}
        for k in pairs(known) do seen[k] = true end
        for _, c in ipairs(hands[2]) do seen[R.key(c)] = true end
        return R.unseen(seen)
    end
    local function gameOver() return score[1] >= GOAL or score[2] >= GOAL end
    local function deal()
        local d = R.deck()
        K.shuffle(d)
        hands = { {}, {} }
        for _ = 1, 5 do for p = 1, 2 do table.insert(hands[p], table.remove(d)) end end
        up = table.remove(d)
        talon = d
        trump = up.s
        known = {}
        remember(up)
        void = {}
        tk, trick, sel = { 0, 0 }, {}, {}
        proposedEver, refused, playedOut = false, false, false
        leader = elder()
        gen = (gen or 0) + 1
        sortHand(hands[1])
        msg = string.format("%s deals. Trump: %s %s", dealer == 1 and "You" or "The computer", SUITCH[trump], SUITNAME[trump])
        if up.r == 13 then
            score[dealer] = score[dealer] + 1
            msg = msg .. string.format(" — the turned-up king scores 1 for %s", dealer == 1 and "you" or "the computer")
        end
        phase = gameOver() and "gameover" or "decide"
        save()
    end

    -- ---------------------------------------------------------------- flow
    local advance
    local function status()
        G.set(string.format("You %d · Computer %d  (first to %d)  ·  Trump %s %s", score[1], score[2], GOAL, SUITCH[trump], SUITNAME[trump]))
    end
    local function later(t, fn)
        local g = gen
        UIManager:scheduleIn(t, function() if not closed and g == gen then fn() end end)
    end
    local function startPlay()
        -- the king of trumps scores 1 for whoever holds it
        for p = 1, 2 do
            for _, c in ipairs(hands[p]) do
                if c.s == trump and c.r == 13 then
                    score[p] = score[p] + 1
                    msg = (msg and (msg .. " · ") or "") .. (p == 1 and "You hold" or "The computer holds") .. " the king of trumps: 1 point"
                end
            end
        end
        sortHand(hands[1])
        phase = gameOver() and "gameover" or "play"
        leader = elder()
        trick = {}
        save()
    end
    local function exchange(p, idx)
        table.sort(idx, function(a, b) return a > b end)
        for _, i in ipairs(idx) do
            local c = table.remove(hands[p], i)
            if p == 2 then remember(c) end
        end
        for _ = 1, #idx do if #talon > 0 then table.insert(hands[p], table.remove(talon)) end end
        sortHand(hands[1])
    end
    local function endHand()
        local w = tk[1] >= 3 and 1 or 2
        local pts = 1
        if tk[w] == 5 then pts = 2
        elseif (w == dealer and playedOut) or (w == elder() and refused) then pts = 2 end
        score[w] = score[w] + pts
        msg = string.format("%s %d tricks to %d: %d point%s%s", w == 1 and "You take" or "The computer takes", tk[w], tk[3 - w], pts, pts > 1 and "s" or "",
            tk[w] == 5 and " (the vole!)" or (pts == 2 and (playedOut and " (played without asking)" or " (refused, and lost)") or ""))
        if gameOver() then
            phase = "gameover"
            if score[1] >= GOAL then stats.won = stats.won + 1 else stats.lost = stats.lost + 1 end
        else
            phase = "handover"
        end
        save()
    end
    local function finishTrick()
        local a, b = trick[1], trick[2]
        local w = R.beats(b.c, a.c, trump) and b.p or a.p
        tk[w] = tk[w] + 1
        trick = {}
        leader = w
        if #hands[1] == 0 then endHand() else msg = w == 1 and "You take the trick" or "The computer takes the trick" end
        advance()
    end
    local function playCard(p, i)
        local c = table.remove(hands[p], i)
        remember(c)
        if p == 1 and trick[1] and c.s ~= trick[1].c.s then
            void[trick[1].c.s] = true
            if c.s ~= trump and trick[1].c.s ~= trump then void[trump] = true end
        end
        trick[#trick + 1] = { p = p, c = c }
        if p == 2 then msg = "The computer plays " .. cname(c) end
        if #trick == 2 then
            phase = "wait"
            status(); G.redraw()
            later(1.6, function() phase = "play"; finishTrick() end)
        else
            leader = leader -- unchanged: the other player answers
            advance()
        end
    end
    local function toMove()
        if phase ~= "play" then return 0 end
        return #trick == 0 and leader or 3 - trick[1].p
    end
    -- the computer's turn, whatever it is
    local function cpu()
        if phase == "decide" and elder() == 2 then
            local v = #talon == 0 and 9 or R.handValue(hands[2], trump, pool(), 1, 20)
            if v > 0.3 then
                if not proposedEver then playedOut = true end
                msg = "The computer plays" .. (proposedEver and "" or " without asking for cards")
                startPlay()
            else
                msg = "The computer proposes an exchange: accept or refuse?"
                phase = "answer"
            end
        elseif phase == "answer" and dealer == 2 then
            local v = R.handValue(hands[2], trump, pool(), 2, 20)
            if v > 0.25 then
                refused = true
                msg = "The computer refuses: play starts (if it loses, you score 2)"
                startPlay()
            else
                msg = "The computer accepts. Tap the cards you want to throw away"
                proposedEver = true
                phase = "discard1"
            end
        elseif phase == "discard1" and elder() == 2 then
            local idx = R.discards(hands[2], trump, math.min(5, #talon))
            exchange(2, idx)
            msg = string.format("The computer changes %d card%s. Throw away any of yours (or none)", #idx, #idx > 1 and "s" or "")
            phase = "discard2"
        elseif phase == "discard2" and dealer == 2 then
            local idx = #talon > 0 and R.discards(hands[2], trump, math.min(5, #talon)) or {}
            exchange(2, idx)
            msg = string.format("The computer takes %d card%s. Play, or propose again?", #idx, #idx == 1 and "" or "s")
            phase = "decide"
        elseif toMove() == 2 then
            local lead = trick[1] and trick[1].c
            local i = R.choose(hands[2], #hands[1], pool(), lead, trump, void, { tk[2], tk[1] }, 24)
            return playCard(2, i)
        else
            return
        end
        advance()
    end
    local function cpuTurn()
        if phase == "decide" then return elder() == 2 end
        if phase == "answer" then return dealer == 2 end
        if phase == "discard1" then return elder() == 2 end
        if phase == "discard2" then return dealer == 2 end
        return toMove() == 2
    end
    advance = function()
        status(); G.redraw()
        if closed or not cpuTurn() then return end
        later(1, cpu)
    end

    -- ---------------------------------------------------------------- drawing
    local function handLayout(w, h)
        local n = #hands[1]
        local cw = math.min(176, math.floor((w - 40 - (n - 1) * 12) / math.max(n, 1)))
        local ch = math.floor(cw * 1.4)
        local pos = {}
        local x0 = math.floor((w - (n * cw + (n - 1) * 12)) / 2)
        for i = 1, n do pos[i] = { x = x0 + (i - 1) * (cw + 12), y = h - ch - 16, w = cw, h = ch } end
        return pos, ch + 16
    end
    -- the two answer buttons drawn on the table, depending on the phase
    local function choices()
        if phase == "decide" and elder() == 1 then
            if #talon == 0 then return { { "Play", "play" } } end
            return { { "Play", "play" }, { "Propose", "propose" } }
        elseif phase == "answer" and dealer == 1 then return { { "Accept", "accept" }, { "Refuse", "refuse" } }
        elseif (phase == "discard1" and elder() == 1) or (phase == "discard2" and dealer == 1) then
            local n = 0
            for _ in pairs(sel) do n = n + 1 end
            if phase == "discard2" then return { { n > 0 and ("Change " .. n) or "Keep my cards", "swap" } } end
            return { { n > 0 and ("Change " .. n) or "Pick cards", "swap" } }
        end
        return {}
    end
    local function choiceBoxes(w, h, hh)
        local cs = choices()
        local bw, bh = 300, 96
        local gap = 40
        local total = #cs * bw + (#cs - 1) * gap
        local out = {}
        for k, c in ipairs(cs) do
            out[k] = { x = math.floor((w - total) / 2) + (k - 1) * (bw + gap), y = h - hh - bh - 70, w = bw, h = bh, text = c[1], id = c[2] }
        end
        return out
    end
    local function card(bb, x, y, w, h, c, faceup)
        K.card(bb, x, y, w, h, c.r == 14 and 1 or c.r, c.s, faceup)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x5A, 0x3A))
        -- computer's hand
        local n2 = #hands[2]
        local bw = 90
        local bx0 = x + math.floor((w - (n2 * (bw + 8) - 8)) / 2)
        for i = 1, n2 do K.card(bb, bx0 + (i - 1) * (bw + 8), y + 14, bw, math.floor(bw * 1.4), 1, 1, false) end
        K.drawText(bb, string.format("Computer%s  ·  tricks %d", dealer == 2 and " (dealer)" or "", tk[2]), 24, x, y + 146, w, 34, K.WHITE, true)
        -- talon and the turned-up card
        local cw, ch = 130, 182
        local dx, dy = x + 30, y + 200
        if #talon > 0 then
            K.card(bb, dx, dy, cw, ch, 1, 1, false)
            K.drawText(bb, tostring(#talon), 30, dx, dy + ch + 6, cw, 40, K.WHITE, true)
        end
        card(bb, dx + cw + 20, dy, cw, ch, up, true)
        K.drawText(bb, "trump", 22, dx + cw + 20, dy + ch + 10, cw, 30, K.C.lyellow, true)
        -- the trick
        local tx = x + math.floor(w / 2) + 60
        for k, t in ipairs(trick) do card(bb, tx + (k - 1) * 150, dy + (t.p == 2 and 0 or 40), cw + 10, ch + 14, t.c, true) end
        -- your hand
        local pos, hh = handLayout(w, h)
        K.drawText(bb, msg or "", 22, x + 20, y + 470, w - 40, 44, K.C.lyellow, true)
        K.drawText(bb, string.format("You%s  ·  tricks %d", dealer == 1 and " (dealer)" or "", tk[1]), 22, x, y + h - hh - 40, w, 30, K.WHITE, true)
        local mv = toMove() == 1
        local okset = {}
        if mv then for _, i in ipairs(R.legal(hands[1], trick[1] and trick[1].c, trump)) do okset[i] = true end end
        for i, c in ipairs(hands[1]) do
            local p = pos[i]
            local lift = sel[i] and 30 or 0
            card(bb, x + p.x, y + p.y - lift, p.w, p.h, c, true)
            if sel[i] then K.rbox(bb, x + p.x - 4, y + p.y - lift - 4, p.w + 8, p.h + 8, false, K.C.orange, 6, 14) end
            if mv and not okset[i] then
                K.rbox(bb, x + p.x + 4, y + p.y + p.h - 36, p.w - 8, 30, K.rgb(0x60, 0x60, 0x60), false, 0, 6)
                K.drawText(bb, "not allowed", 18, x + p.x, y + p.y + p.h - 36, p.w, 30, K.WHITE)
            end
        end
        for _, b in ipairs(choiceBoxes(w, h, hh)) do
            K.rbox(bb, x + b.x, y + b.y, b.w, b.h, K.C.lyellow, K.BLACK, 4, 20)
            K.drawText(bb, b.text, 34, x + b.x, y + b.y, b.w, b.h, K.BLACK, true)
        end
        if phase == "handover" or phase == "gameover" then
            local bx, bwid, bhh = x + 70, w - 140, 360
            local by = y + math.floor((h - bhh) / 2) - 60
            K.rbox(bb, bx, by, bwid, bhh, K.WHITE, K.BLACK, 3, 24)
            local title = phase == "gameover" and (score[1] >= GOAL and "You win the game! ★" or "The computer wins the game") or "Hand over"
            K.drawText(bb, title, 42, bx, by + 24, bwid, 64, (phase == "gameover" and score[1] >= GOAL) and K.C.green or K.BLACK, true)
            K.drawText(bb, string.format("Score: you %d · computer %d", score[1], score[2]), 30, bx, by + 110, bwid, 48, K.BLACK, true)
            K.drawText(bb, string.format("Games won %d · lost %d", stats.won, stats.lost), 24, bx, by + 175, bwid, 40, K.DARK)
            K.drawText(bb, phase == "gameover" and "Tap for a new game" or "Tap for the next deal", 28, bx, by + 260, bwid, 50, K.C.blue, true)
        end
    end
    local function nextDeal()
        if phase == "gameover" then score = { 0, 0 } end
        dealer = 3 - dealer
        deal()
        advance()
    end
    local function tap(tx, ty)
        if phase == "handover" or phase == "gameover" then return nextDeal() end
        local pos, hh = handLayout(G.bw, G.bh)
        for _, b in ipairs(choiceBoxes(G.bw, G.bh, hh)) do
            if tx >= b.x and tx < b.x + b.w and ty >= b.y and ty < b.y + b.h then
                if b.id == "play" then
                    if not proposedEver then playedOut = true end
                    msg = "You play" .. (proposedEver and "" or " without asking (lose and the computer scores 2)")
                    startPlay()
                elseif b.id == "propose" then
                    msg = "You propose an exchange…"
                    phase = "answer"
                elseif b.id == "accept" then
                    proposedEver = true
                    msg = "You accept: the computer throws away cards first"
                    phase = "discard1"
                elseif b.id == "refuse" then
                    refused = true
                    msg = "You refuse: play starts (lose it and the computer scores 2)"
                    startPlay()
                elseif b.id == "swap" then
                    local idx = {}
                    for i in pairs(sel) do idx[#idx + 1] = i end
                    if phase == "discard1" and #idx == 0 then msg = "Tap at least one card to throw away"; return advance() end
                    if #idx > #talon then msg = "Only " .. #talon .. " cards are left to draw"; return advance() end
                    exchange(1, idx)
                    sel = {}
                    if phase == "discard1" then
                        msg = string.format("You change %d. The computer's turn to change", #idx)
                        phase = "discard2"
                    else
                        msg = "Your move: play, or propose again"
                        phase = "decide"
                    end
                end
                return advance()
            end
        end
        for i, p in ipairs(pos) do
            if tx >= p.x and tx < p.x + p.w + 12 and ty >= p.y - 30 and ty < p.y + p.h then
                if (phase == "discard1" and elder() == 1) or (phase == "discard2" and dealer == 1) then
                    if sel[i] then sel[i] = nil else sel[i] = true end
                    return advance()
                end
                if toMove() ~= 1 then return end
                local ok = false
                for _, j in ipairs(R.legal(hands[1], trick[1] and trick[1].c, trump)) do if j == i then ok = true end end
                if not ok then
                    msg = "Follow suit and win the trick if you can; with none of the suit, trump if you can"
                    return advance()
                end
                return playCard(1, i)
            end
        end
    end
    deal()
    G = K.game{ title = "Écarté", color = K.rgb(0x2A, 0x5A, 0x3A), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function() K.confirm("Start a new game? The score goes back to 0–0.", function()
              score = { 0, 0 }; dealer = math.random(2); deal(); advance() end) end },
          { text = "Score", callback = function() K.info(string.format("This game: you %d, computer %d (first to %d)\nGames won %d, lost %d", score[1], score[2], GOAL, stats.won, stats.lost)) end } } } }
    advance(); G.show()
end
