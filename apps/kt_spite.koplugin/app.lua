-- Spite and Malice: race the computer to empty your pay-off pile onto the shared building piles
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("spite")
    local tally = st:readSetting("tally")
    -- a damaged tally keeps what is readable; the rest restarts at 0
    if type(tally) ~= "table" then tally = {} end
    for _, k in ipairs{ "w", "l", "d" } do if type(tally[k]) ~= "number" or tally[k] < 0 then tally[k] = 0 end end
    local MAXTURNS = 400
    local G, sel, busy, over, msg, turns
    local GB
    local INK = K.rgb(0x18, 0x18, 0x20)
    local LIGHT = K.rgb(0xE8, 0xF0, 0xE0)
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }

    local function status(m)
        if m then return GB.set(m) end
        if not G then return end
        if over then
            local t = (over == 1) and "You win! ★ Your pay-off pile is empty" or ((over == 2) and "The computer emptied its pay-off pile first" or "Draw: the game ran out of moves")
            return GB.set(t .. string.format("  (won %d · lost %d)", tally.w, tally.l))
        end
        if busy then return GB.set("The computer is playing…") end
        GB.set(string.format("Pay-off: you %d · computer %d · stock %d", #G.p[1].pay, #G.p[2].pay, #G.stock))
    end
    local function finish(w)
        over = w
        if w == 1 then tally.w = tally.w + 1 elseif w == 2 then tally.l = tally.l + 1 else tally.d = tally.d + 1 end
        st:saveSetting("tally", tally); st:flush()
        msg = nil
        status(); GB.redraw(true)
    end
    local cpuTurn, startTurn, cpuIdle
    -- with an empty hand and nothing left to draw you can't discard to end the turn: once nothing
    -- else can be played either, the turn passes (and when neither side can do anything, it's a draw)
    local function passIfStuck()
        if over or G.turn ~= 1 or #G.p[1].hand > 0 then return false end
        for _, src in ipairs(R.sources(G, 1)) do
            local c = R.cardAt(G, 1, src)
            for b = 1, R.NB do if c and R.fits(c, G.build[b]) then return false end end
        end
        if cpuIdle then finish(0) else msg = "No cards left to draw or play: your turn passes"; startTurn(2) end
        return true
    end
    function startTurn(p)
        G.turn = p
        turns = turns + 1
        if turns > MAXTURNS then return finish(0) end
        R.draw(G, p)
        sel = nil
        if p == 2 then return cpuTurn() end
        msg = "Your turn: play cards onto the centre, then discard one to end the turn"
        if passIfStuck() then return end
        status(); GB.redraw(turns % 8 == 1)
    end
    function cpuTurn()
        busy = true
        status(); GB.redraw()
        local played = 0
        local function stepPlay()
            if not busy or over then return end
            local src, b = R.nextPlay(G, 2)
            if src then
                local c = R.cardAt(G, 2, src)
                R.build(G, 2, src, b)
                played = played + 1
                msg = "The computer plays " .. RN[c.r] .. K.SUITS[c.s] .. (src.kind == "pay" and " from its pay-off pile" or "")
                if R.won(G, 2) then busy = false; return finish(2) end
                GB.redraw()
                UIManager:scheduleIn(0.9, stepPlay)
                return
            end
            cpuIdle = played == 0 and #G.p[2].hand == 0
            if #G.p[2].hand > 0 then
                local i, d = R.chooseDiscard(G, 2)
                R.discard(G, 2, i, d)
            end
            busy = false
            startTurn(1)
        end
        UIManager:scheduleIn(0.9, stepPlay)
    end
    local function newGame()
        G = R.new()
        over, busy, sel, msg, turns = nil, false, nil, nil, 0
        -- the player with the higher pay-off card starts
        local a, b = G.p[1].pay[#G.p[1].pay], G.p[2].pay[#G.p[2].pay]
        G.first = (b.r > a.r) and 2 or 1
        startTurn(G.first)
    end

    -- ---------------------------------------------------------------- layout & painting
    local CW, CH = 110, 154
    local function geo(w, h)
        local L = {}
        L.colX = {}
        for k = 1, 4 do L.colX[k] = 160 + (k - 1) * (CW + 22) end
        L.cpuY, L.cpuH = 8, 240
        L.midY = L.cpuY + L.cpuH + 26
        L.youY = L.midY + CH + 60
        L.handY = h - CH - 10
        L.youH = L.handY - 14 - L.youY
        L.handX = {}
        local n = G and #G.p[1].hand or 5
        local step = math.min(CW + 30, math.floor((w - 40 - CW) / math.max(1, n - 1)))
        for i = 1, n do L.handX[i] = 20 + (i - 1) * step end
        return L
    end
    local function fanStep(n, room) if n <= 1 then return 0 end return math.max(10, math.min(36, math.floor((room - CH) / (n - 1)))) end
    local function drawCard(bb, x, y, c, selected)
        K.card(bb, x, y, CW, CH, c.r, c.s, true, selected)
    end
    local function slot(bb, x, y, text)
        K.rbox(bb, x, y, CW, CH, false, K.rgb(0x60, 0xA0, 0x70), 2, 12)
        if text then K.drawText(bb, text, 22, x, y, CW, CH, K.rgb(0x80, 0xC0, 0x90)) end
    end
    local function isSel(kind, i) return sel and sel.kind == kind and (sel.i == i) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        if not G then return end
        local L = geo(w, h)
        local P1, P2 = G.p[1], G.p[2]
        -- computer: pay-off and discard piles (fanned down), hand count
        K.drawTextL(bb, "Computer", 22, x + 20, y + L.cpuY, LIGHT, true)
        if #P2.pay > 0 then drawCard(bb, x + 20, y + L.cpuY + 30, P2.pay[#P2.pay]) else slot(bb, x + 20, y + L.cpuY + 30) end
        K.drawText(bb, #P2.pay .. " left", 22, x + 20, y + L.cpuY + 30 + CH, CW, 30, LIGHT, true)
        for k = 1, 4 do
            local d = P2.disc[k]
            local step = fanStep(#d, L.cpuH)
            if #d == 0 then slot(bb, x + L.colX[k], y + L.cpuY) end
            for i, c in ipairs(d) do drawCard(bb, x + L.colX[k], y + L.cpuY + (i - 1) * step, c) end
        end
        local rx = L.colX[4] + CW + 30
        K.drawText(bb, "hand: " .. #P2.hand, 24, x + rx, y + L.cpuY + 60, w - rx - 10, 40, LIGHT, true)
        -- the stock and the building piles
        if #G.stock > 0 then K.card(bb, x + 20, y + L.midY, CW, CH, 1, 1, false) else slot(bb, x + 20, y + L.midY, "empty") end
        K.drawText(bb, "stock " .. #G.stock, 20, x + 20, y + L.midY + CH, CW, 28, LIGHT)
        for b = 1, 4 do
            local pile = G.build[b]
            local bx = x + L.colX[b]
            if #pile == 0 then slot(bb, bx, y + L.midY, "A")
            else
                local top = pile[#pile]
                drawCard(bb, bx, y + L.midY, top)
                if top.r == 13 then
                    K.rbox(bb, bx + CW - 52, y + L.midY + CH - 46, 48, 40, K.C.yellow, INK, 2, 8)
                    K.drawText(bb, RN[#pile], 22, bx + CW - 52, y + L.midY + CH - 46, 48, 40, INK, true)
                end
            end
            K.drawText(bb, #pile < 12 and ("next " .. RN[#pile + 1]) or "", 20, bx, y + L.midY + CH, CW, 28, LIGHT)
        end
        K.drawText(bb, "K = any card", 20, x + rx, y + L.midY + 50, w - rx - 10, 30, LIGHT)
        if msg then K.drawText(bb, msg, 22, x + 10, y + L.midY + CH + 26, w - 20, 30, K.C.lyellow, true) end
        -- you: pay-off and discard piles (fanned down), hand
        if #P1.pay > 0 then drawCard(bb, x + 20, y + L.youY, P1.pay[#P1.pay], isSel("pay")) else slot(bb, x + 20, y + L.youY) end
        K.drawText(bb, #P1.pay .. " left", 22, x + 20, y + L.youY + CH, CW, 30, LIGHT, true)
        for k = 1, 4 do
            local d = P1.disc[k]
            local step = fanStep(#d, L.youH)
            if #d == 0 then slot(bb, x + L.colX[k], y + L.youY, "discard") end
            for i, c in ipairs(d) do drawCard(bb, x + L.colX[k], y + L.youY + (i - 1) * step, c, i == #d and isSel("disc", k)) end
        end
        K.drawText(bb, "Pay-off ↑", 20, x + rx, y + L.youY + 10, w - rx - 10, 30, LIGHT)
        for i, c in ipairs(P1.hand) do
            local lift = isSel("hand", i) and -18 or 0
            K.card(bb, x + L.handX[i], y + L.handY + lift, CW + 20, CH, c.r, c.s, true, isSel("hand", i))
        end
    end
    local function within(tx, ty, bx, by, bw, bh) return tx >= bx and tx < bx + bw and ty >= by and ty < by + bh end
    local function tap(tx, ty)
        if not G or over or busy or G.turn ~= 1 then return end
        local L = geo(GB.bw, GB.bh)
        local P = G.p[1]
        -- hand
        if ty >= L.handY - 20 then
            for i = #P.hand, 1, -1 do
                if within(tx, ty, L.handX[i], L.handY - 20, CW + 20, CH + 20) then
                    sel = isSel("hand", i) and nil or { kind = "hand", i = i }
                    msg = sel and "Tap a centre pile to play it, or one of your discard piles to end your turn" or nil
                    return GB.redraw()
                end
            end
            return
        end
        -- building piles
        if ty >= L.midY and ty < L.midY + CH + 20 then
            for b = 1, 4 do
                if within(tx, ty, L.colX[b] - 10, L.midY, CW + 20, CH + 20) then
                    if not sel then msg = "First tap a card: from your hand, your pay-off pile or a discard pile"; return GB.redraw() end
                    local c = R.cardAt(G, 1, sel)
                    if R.build(G, 1, sel, b) then
                        msg = nil
                        sel = nil
                        if R.won(G, 1) then return finish(1) end
                        if passIfStuck() then return end
                        status(); return GB.redraw()
                    end
                    msg = "That pile needs " .. RN[#G.build[b] + 1] .. " (or a K)" .. (c and (", not " .. RN[c.r]) or "")
                    return GB.redraw()
                end
            end
            return
        end
        -- your pay-off and discard piles
        if ty >= L.youY then
            if within(tx, ty, 20, L.youY, CW, CH) then
                if #P.pay > 0 then sel = isSel("pay") and nil or { kind = "pay" } end
                msg = nil
                return GB.redraw()
            end
            for k = 1, 4 do
                if within(tx, ty, L.colX[k] - 10, L.youY, CW + 20, L.youH) then
                    if sel and sel.kind == "hand" then
                        R.discard(G, 1, sel.i, k)
                        sel = nil
                        msg = nil
                        return startTurn(2)
                    end
                    if #P.disc[k] > 0 then sel = isSel("disc", k) and nil or { kind = "disc", i = k } end
                    msg = sel and "Tap a centre pile to play this card" or nil
                    return GB.redraw()
                end
            end
        end
    end

    GB = K.game{ title = "Spite and Malice", color = K.rgb(0x7A, 0x1E, 0x2E), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "spite",
            get = function()
                if not G or over then return nil end
                if busy or G.turn ~= 1 then return false end
                return { g = G, turns = turns }
            end,
            set = function(t)
                if type(t.g) ~= "table" or type(t.g.p) ~= "table" or type(t.g.build) ~= "table" then return false end
                G, turns = t.g, t.turns or 0
                over, busy, sel, msg = nil, false, nil, "Your turn"
                G.turn = 1
            end },
        rows = { {
            { text = "Rules", callback = function()
                K.info("Be first to empty your pay-off pile (left). Build the four centre piles up from A to Q, any suits; a K is wild. Play from your hand, your pay-off top or your discard tops. Play all five hand cards and you draw five more. End your turn by putting a hand card on one of your four discard piles.", 12)
            end },
            { text = "New game", callback = function()
                K.confirm("Give up this game and start a new one?", function() busy = false; newGame() end)
            end },
        } } }
    -- a damaged saved game (missing piles, wrong types) is dropped for a new one instead of crashing
    if G and not pcall(status) then G = nil end
    if not G then
        G = nil
        newGame()
    end
    status()
    GB.show()
    if G and G.turn == 2 and not busy and not over then cpuTurn() end
    if G and G.turn == 1 and not busy and not over then passIfStuck() end
end
