-- Card Rack: get your ten slots into rising order before the computer does
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("cardrack")
    local skill = st:readSetting("skill") or 2
    local record = st:readSetting("record") or { w = 0, l = 0 }
    local H, score, phase, held, busy, msg, roundWin, starter
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local function valCol(v)
        local t = (v - 1) / (R.N - 1)
        -- low numbers cool blue, high warm orange
        return K.rgb(math.floor(0x40 + t * 0xB0), math.floor(0x90 + t * 0x20), math.floor(0xE0 - t * 0xC0))
    end

    local function status(m)
        if m then return G.set(m) end
        if not H then return end
        G.set(string.format("You %d · Computer %d (to %d) · your run %d", score[1], score[2], R.GOAL, R.run(H.racks[1])))
    end
    local function save()
        if not H or busy or phase ~= "choose" then return end
        st:saveSetting("game", { h = H, score = score, starter = starter }); st:flush()
    end
    local function endRound(w)
        roundWin = w
        for p = 1, 2 do score[p] = score[p] + R.score(H.racks[p], p == w) end
        phase = (score[1] >= R.GOAL or score[2] >= R.GOAL) and "over" or "round"
        if phase == "over" then
            local win = (score[1] >= score[2]) and 1 or 2
            if win == 1 then record.w = record.w + 1 else record.l = record.l + 1 end
            st:saveSetting("record", record)
        end
        st:saveSetting("game", nil); st:flush()
        msg = nil
        status(); G.redraw(true)
    end
    local function cpu()
        busy = true
        phase = "cpu"
        msg = "The computer is playing…"
        G.redraw()
        UIManager:scheduleIn(1.2, function()
            if not H or phase ~= "cpu" then busy = false return end
            local r = R.cpuTurn(H, 2, skill)
            if r.took == "disc" then
                msg = string.format("The computer took the %d and put it in slot %d", r.card, r.slot)
            elseif r.slot then
                msg = string.format("The computer drew a card, kept it in slot %d and threw the %d", r.slot, H.disc[#H.disc])
            else
                msg = string.format("The computer drew the %d and threw it away", r.card)
            end
            busy = false
            if R.inOrder(H.racks[2]) then return endRound(2) end
            phase = "choose"
            save()
            status(); G.redraw()
        end)
    end
    local function newRound()
        H = R.deal()
        held, roundWin = nil, nil
        starter = 3 - (starter or 2)
        phase = "choose"
        msg = "Take the top discard, or draw from the deck"
        if starter == 2 then cpu() end
    end
    local function newGame()
        score = { 0, 0 }
        starter = nil
        newRound()
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w, h)
        local L = {}
        L.rx, L.rw = 16, 620
        L.slotH = math.floor((h - 16) / R.SLOTS)
        L.px = L.rx + L.rw + 24
        L.pw = w - L.px - 12
        L.cw, L.ch = 140, 190
        L.deckX, L.discX = L.px, L.px + L.cw + 20
        L.cardsY = 380
        return L
    end
    local function slotY(L, k) return 8 + (R.SLOTS - k) * L.slotH end
    local function bigCard(bb, x, y, L, v, hl)
        K.rbox(bb, x, y, L.cw, L.ch, hl and K.C.lyellow or K.WHITE, hl and K.C.orange or INK, hl and 6 or 3, 14)
        K.fill(bb, x + 10, y + 12, L.cw - 20, 18, valCol(v))
        K.drawText(bb, tostring(v), 64, x, y + 30, L.cw, L.ch - 40, INK, true)
    end
    local function panel(bb, x, y, w, lines)
        local ph = 60 + #lines * 48
        local py = y + 260
        K.rbox(bb, x + 60, py, w - 120, ph, K.WHITE, INK, 3, 20)
        for i, l in ipairs(lines) do K.drawText(bb, l[1], l[2] or 30, x + 70, py + 22 + (i - 1) * 48, w - 140, 48, l[3] or INK, l[4]) end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x3A, 0x50))
        if not H then return end
        local L = geo(w, h)
        local rack = H.racks[1]
        local runN = R.run(rack)
        local placing = phase == "placeDrawn" or phase == "placeDisc"
        for k = 1, R.SLOTS do
            local v = rack[k]
            local sy = y + slotY(L, k)
            local bh = L.slotH - 8
            K.drawText(bb, tostring(k), 26, x + L.rx, sy, 44, bh, K.rgb(0xB0, 0xC0, 0xD0), true)
            local bx = x + L.rx + 50
            local full = L.rw - 50
            K.rbox(bb, bx, sy, full, bh, placing and K.C.lyellow or K.rgb(0xF4, 0xF2, 0xEC), k <= runN and K.C.green or K.rgb(0x90, 0x90, 0x90), k <= runN and 5 or 2, 12)
            local len = math.floor((full - 120) * v / R.N)
            K.rrect(bb, bx + 110, sy + 14, math.max(10, len), bh - 28, valCol(v), 8)
            K.drawText(bb, tostring(v), math.floor(bh * 0.5), bx + 6, sy, 100, bh, INK, true)
        end
        -- the computer's rack: hidden
        K.drawTextL(bb, "Computer", 22, x + L.px, y + 8, K.rgb(0xD0, 0xE0, 0xF0), true)
        for k = 1, R.SLOTS do
            local sy = y + 40 + (R.SLOTS - k) * 30
            K.rbox(bb, x + L.px, sy, L.pw, 24, K.C.blue, K.rgb(0x10, 0x20, 0x50), 2, 6)
            if phase == "round" or phase == "over" then
                K.drawText(bb, tostring(H.racks[2][k]), 18, x + L.px, sy, L.pw, 24, K.WHITE, true)
            end
        end
        -- deck and discards
        local cy = y + L.cardsY
        K.drawText(bb, "deck " .. #H.deck, 22, x + L.deckX, cy - 32, L.cw, 30, K.rgb(0xD0, 0xE0, 0xF0), true)
        K.drawText(bb, "discard", 22, x + L.discX, cy - 32, L.cw, 30, K.rgb(0xD0, 0xE0, 0xF0), true)
        if phase == "placeDrawn" then bigCard(bb, x + L.deckX, cy, L, held, true)
        else
            K.rbox(bb, x + L.deckX, cy, L.cw, L.ch, K.C.blue, INK, 3, 14)
            K.border(bb, x + L.deckX + 8, cy + 8, L.cw - 16, L.ch - 16, 2, K.WHITE, 10)
        end
        local top = H.disc[#H.disc]
        if phase == "placeDisc" then
            bigCard(bb, x + L.discX, cy, L, held, true)
        elseif top then bigCard(bb, x + L.discX, cy, L, top, false) end
        if msg then K.drawWrapped(bb, msg, 24, x + L.px, cy + L.ch + 24, L.pw, K.WHITE, true) end
        if phase == "round" or phase == "over" then
            local lines = {}
            if phase == "over" then
                local win = (score[1] >= score[2]) and 1 or 2
                lines[#lines + 1] = { win == 1 and "You win the game! ★" or "The computer wins the game", 36, win == 1 and K.C.green or K.C.red, true }
            else
                lines[#lines + 1] = { roundWin == 1 and "Card Rack! Your rack is in order" or "The computer's rack is in order", 32, INK, true }
            end
            lines[#lines + 1] = { string.format("You +%d · Computer +%d", R.score(H.racks[1], roundWin == 1), R.score(H.racks[2], roundWin == 2)), 28 }
            lines[#lines + 1] = { string.format("Total: you %d · computer %d (to %d)", score[1], score[2], R.GOAL), 28, INK, true }
            if phase == "over" then lines[#lines + 1] = { string.format("Games won %d · lost %d", record.w, record.l), 26 } end
            lines[#lines + 1] = { phase == "over" and "Tap for a new game" or "Tap for the next round", 28, K.C.blue, true }
            panel(bb, x, y, w, lines)
        end
    end
    local function within(tx, ty, bx, by, bw, bh) return tx >= bx and tx < bx + bw and ty >= by and ty < by + bh end
    local function placeIn(k)
        local rack = H.racks[1]
        local old = rack[k]
        rack[k] = held
        table.insert(H.disc, old)
        msg = string.format("%d went into slot %d; the %d is discarded", held, k, old)
        held = nil
        if R.inOrder(rack) then return endRound(1) end
        status()
        cpu()
    end
    local function tap(tx, ty)
        if not H or busy then return end
        if phase == "round" then newRound(); status(); return G.redraw(true) end
        if phase == "over" then newGame(); status(); return G.redraw(true) end
        local L = geo(G.bw, G.bh)
        local onDeck = within(tx, ty, L.deckX, L.cardsY, L.cw, L.ch)
        local onDisc = within(tx, ty, L.discX, L.cardsY, L.cw, L.ch)
        if phase == "choose" then
            if onDeck then
                held = R.draw(H); phase = "placeDrawn"
                msg = "You drew the " .. held .. ": tap a slot to put it in, or tap the discards to throw it away"
                return G.redraw()
            end
            if onDisc then
                held = table.remove(H.disc); phase = "placeDisc"
                msg = "Tap the slot for the " .. held .. " (tap the discards again to put it back)"
                return G.redraw()
            end
            return
        end
        if phase == "placeDisc" and onDisc then
            table.insert(H.disc, held); held = nil; phase = "choose"
            msg = "Take the top discard, or draw from the deck"
            return G.redraw()
        end
        if phase == "placeDrawn" and onDisc then
            table.insert(H.disc, held)
            msg = "You threw the " .. held .. " away"
            held = nil
            status()
            return cpu()
        end
        if tx < L.rx + L.rw then
            local k = R.SLOTS - math.floor((ty - 8) / L.slotH)
            if k >= 1 and k <= R.SLOTS then return placeIn(k) end
        end
    end

    G = K.game{ title = "Card Rack", color = K.rgb(0x1E, 0x40, 0x70), paint = paint, tap = tap, on_close = on_close,
        rows = { {
            { text = "Computer: " .. (skill == 1 and "easy" or "smart"), callback = function()
                K.choose("Computer player", { "Easy", "Smart" }, function(i)
                    skill = i; st:saveSetting("skill", skill); st:flush()
                    K.info("The computer now plays " .. (i == 1 and "easy" or "smart") .. ".")
                end)
            end },
            { text = "New game", callback = function()
                K.confirm("Start a new game?", function() busy = false; newGame(); status(); G.redraw(true) end)
            end },
        } } }
    local saved = st:readSetting("game")
    if type(saved) == "table" and type(saved.h) == "table" and type(saved.score) == "table" and type(saved.h.racks) == "table" then
        H, score, starter = saved.h, saved.score, saved.starter or 1
        phase, held, busy, roundWin = "choose", nil, false, nil
        msg = "Your turn: take the top discard, or draw from the deck"
    else
        newGame()
    end
    status()
    G.show()
end
