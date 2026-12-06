-- Palace: the shedding card game. Hand, then three face-up cards, then three blind ones; 2 resets, 10 burns
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("palace")
    local stats = st:readSetting("stats", { games = 0, wins = 0, last = 0 })
    local nOpp = st:readSetting("opponents", 2)
    local NAMESET = { [1] = { "You", "North" }, [2] = { "You", "West", "East" }, [3] = { "You", "West", "North", "East" } }
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local SU = { "♠", "♥", "♦", "♣" }
    local s, NAMES, phase, sel, msg, G, result, swapPick
    local closed, gen = false, 0
    local function cname(c) return RN[c.r] .. SU[c.s] end
    local function who(p) return p == 1 and "You" or NAMES[p] end

    local function newGame()
        gen = gen + 1
        s = R.new(nOpp + 1)
        NAMES = NAMESET[nOpp]
        for p = 2, s.n do R.swapAI(s.players[p]) end
        phase, sel, msg, result, swapPick = "swap", {}, nil, nil, nil
    end

    local advance
    local function status()
        if phase == "swap" then return G.set("Swap: tap a hand card, then a table card · then Start") end
        if phase == "over" then return G.set(result or "Game over") end
        local src = R.source(s, 1)
        local t = s.turn == 1 and ("Your turn" .. (src == "up" and " · play from your face-up cards" or (src == "down" and " · flip a blind card" or ""))) or (NAMES[s.turn] .. " is playing…")
        G.set(t .. " · deck " .. #s.deck)
    end
    local ORD = { "1st", "2nd", "3rd", "4th" }
    local function checkEnd()
        local place
        for i, q in ipairs(s.out) do if q == 1 then place = i end end
        if place or R.over(s) then
            phase = "over"
            stats.games = stats.games + 1
            if place == 1 then stats.wins = stats.wins + 1 end
            if not place then stats.last = stats.last + 1 end
            st:saveSetting("stats", stats); st:flush()
            if place == 1 then result = "You're out first: you win! ★"
            elseif place then result = "You finished " .. ORD[place] .. " — not the last, phew"
            else result = "You're left holding cards: you're the last" end
            return true
        end
    end
    local function after(p, text)
        msg = text
        if checkEnd() then status(); G.redraw(true) return end
        advance()
    end
    local function doPlay(p, idx)
        local src = R.source(s, p)
        local P = s.players[p]
        local cards = {}
        for _, i in ipairs(idx) do cards[#cards + 1] = src == "hand" and P.hand[i] or P[src][i] end
        local names = {}
        for _, c in ipairs(cards) do names[#names + 1] = cname(c) end
        local res = R.play(s, p, idx)
        local t = who(p) .. (p == 1 and " play " or " plays ") .. table.concat(names, " ")
        if res == "burn" then t = t .. " · the pile burns!" .. (R.isOut(s, p) and "" or (p == 1 and " Go again" or " and goes again")) end
        after(p, t)
    end
    local function doPick(p)
        local n = #s.pile
        R.pickUp(s, p)
        after(p, who(p) .. (p == 1 and " pick up " or " picks up ") .. n .. " card" .. (n == 1 and "" or "s"))
    end
    local function doFlip(p, k)
        local n = #s.pile
        local c, ok, res = R.flip(s, p, k)
        local t
        if ok then t = who(p) .. (p == 1 and " flip " or " flips ") .. cname(c) .. ": it plays" .. (res == "burn" and " and burns the pile!" or "")
        else t = who(p) .. (p == 1 and " flip " or " flips ") .. cname(c) .. ": too low, pick up " .. (n + 1) end
        after(p, t)
    end
    advance = function()
        status(); G.redraw()
        if closed or phase ~= "play" or s.turn == 1 then return end
        local g = gen
        UIManager:scheduleIn(1.2, function()
            if closed or g ~= gen or phase ~= "play" or s.turn == 1 then return end
            local p = s.turn
            local m = R.choose(s, p)
            if m.kind == "play" then doPlay(p, m.idx)
            elseif m.kind == "flip" then doFlip(p, m.k)
            else doPick(p) end
        end)
    end

    -- ---------------------------------------------------------------- layout
    local TCW, TCH = 120, 168      -- your table cards
    local OCW, OCH = 64, 90        -- opponents' table cards
    local function tableY() return 470 end
    local function tablePos(w, k) -- slot k of your table
        local gap = 30
        local x0 = math.floor((w - (3 * TCW + 2 * gap)) / 2)
        return x0 + (k - 1) * (TCW + gap), tableY()
    end
    local function handLayout(w, h)
        local n = #s.players[1].hand
        local rows = n <= 9 and 1 or (n <= 20 and 2 or 3)
        local per = math.ceil(math.max(n, 1) / rows)
        local cw = n <= 7 and 130 or 110
        local ch = math.floor(cw * 1.4)
        local rowoff = math.floor(ch * 0.58)
        local top = h - 8 - ch - (rows - 1) * rowoff
        local pos = {}
        for i = 1, n do
            local r = math.floor((i - 1) / per)
            local k = (i - 1) % per
            local inrow = math.min(per, n - r * per)
            local step = inrow > 1 and math.min(cw + 8, math.floor((w - 20 - cw) / (inrow - 1))) or cw
            local x0 = math.floor((w - (step * (inrow - 1) + cw)) / 2)
            pos[i] = { x = x0 + k * step, y = top + r * rowoff }
        end
        return cw, ch, pos
    end
    local function selection()
        local src = R.source(s, 1)
        if src ~= "hand" and src ~= "up" then return nil end
        local P = s.players[1]
        local idx, rank = {}, nil
        for i in pairs(sel) do
            local c = src == "hand" and P.hand[i] or P.up[i]
            if not c then return nil end
            if rank and c.r ~= rank then return nil, "Pick cards of one rank" end
            rank = c.r
            idx[#idx + 1] = i
        end
        if #idx == 0 then return nil end
        local c = src == "hand" and P.hand[idx[1]] or P.up[idx[1]]
        if not R.canPlay(c, s.pile) then return nil, cname(c) .. " is too low: play higher, a 2 or a 10, or pick up" end
        return idx
    end
    local function canAny()
        local src = R.source(s, 1)
        local P = s.players[1]
        if src == "down" then return true end
        local list = src == "hand" and P.hand or P.up
        for i = 1, (src == "hand" and #list or 3) do if list[i] and R.canPlay(list[i], s.pile) then return true end end
        return false
    end

    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        -- opponents
        local no = s.n - 1
        for i = 1, no do
            local p = i + 1
            local pw = math.floor((w - 20) / no) - 10
            local px = x + 10 + (i - 1) * (pw + 10)
            local on = s.turn == p and phase == "play"
            K.rbox(bb, px, y + 8, pw, 186, on and K.C.lyellow or K.rgb(0x1E, 0x5A, 0x3C), false, nil, 16)
            local P = s.players[p]
            local out = R.isOut(s, p)
            K.drawText(bb, NAMES[p] .. (out and " · out" or ""), 26, px, y + 12, pw, 36, on and K.BLACK or K.WHITE, true)
            K.drawText(bb, #P.hand .. " in hand", 22, px, y + 46, pw, 30, on and K.DARK or K.C.lyellow)
            local tw = 3 * OCW + 2 * 10
            local tx = px + math.floor((pw - tw) / 2)
            for k = 1, 3 do
                local cx = tx + (k - 1) * (OCW + 10)
                if P.down[k] then K.card(bb, cx, y + 84, OCW, OCH, 1, 1, false) end
                local c = P.up[k]
                if c then K.card(bb, cx, y + 98, OCW, OCH, c.r, c.s, true) end
            end
        end
        -- deck, pile and burned
        local my = y + 214
        local cw, ch = 130, 182
        if #s.deck > 0 then
            K.card(bb, x + 40, my, cw, ch, 1, 1, false)
            K.drawText(bb, #s.deck .. " left", 22, x + 40, my + ch + 2, cw, 30, K.WHITE)
        else K.drawText(bb, "deck empty", 22, x + 40, my + 70, cw, 30, K.C.lgreen) end
        local pile = s.pile
        if #pile == 0 then
            K.rbox(bb, x + math.floor(w / 2) - 65, my, cw, ch, false, K.C.lgreen, 3, 14)
            K.drawText(bb, "empty", 24, x + math.floor(w / 2) - 65, my + 70, cw, 40, K.C.lgreen)
        else
            -- the top few cards, fanned
            local show = math.min(#pile, 4)
            local x0 = x + math.floor(w / 2) - 65 - (show - 1) * 18
            for i = #pile - show + 1, #pile do
                local c = pile[i]
                K.card(bb, x0 + (i - (#pile - show + 1)) * 36, my, cw, ch, c.r, c.s, true)
            end
            K.drawText(bb, #pile .. " in pile", 22, x + math.floor(w / 2) - 100, my + ch + 2, 200, 30, K.WHITE)
        end
        K.drawText(bb, "burned", 22, x + w - 170, my + 50, 130, 30, K.C.lgreen)
        K.drawText(bb, tostring(s.burned), 40, x + w - 170, my + 84, 130, 50, K.WHITE, true)
        if msg then K.drawText(bb, msg, 25, x, y + 430, w, 36, K.C.lyellow, true) end
        -- your table cards
        local P = s.players[1]
        local src = phase == "play" and R.source(s, 1)
        for k = 1, 3 do
            local tx, ty = tablePos(w, k)
            if P.down[k] then
                K.card(bb, x + tx, y + ty, TCW, TCH, 1, 1, false)
                if src == "down" and s.turn == 1 then K.border(bb, x + tx - 4, y + ty - 4, TCW + 8, TCH + 8, 4, K.C.orange, 16) end
            end
            local c = P.up[k]
            if c then
                local raised = (src == "up" and sel[k]) or (phase == "swap" and swapPick and swapPick.up == k)
                K.card(bb, x + tx, y + ty + 22 - (raised and 22 or 0), TCW, TCH, c.r, c.s, true, raised or false)
            end
        end
        -- your hand
        local hcw, hch, pos = handLayout(w, h)
        for i, c in ipairs(P.hand) do
            local up = (src == "hand" and sel[i]) or (phase == "swap" and swapPick and swapPick.hand == i)
            K.card(bb, x + pos[i].x, y + pos[i].y - (up and 30 or 0), hcw, hch, c.r, c.s, true, up or false)
        end
        if phase == "over" then
            local bx, bw = x + 60, w - 120
            K.rbox(bb, bx, y + 300, bw, 220, K.WHITE, K.BLACK, 3, 24)
            local won = result and result:find("win")
            K.drawText(bb, result or "", 30, bx + 10, y + 330, bw - 20, 60, won and K.C.green or K.BLACK, true)
            K.drawText(bb, "Tap New game to play again", 24, bx, y + 430, bw, 40, K.C.blue)
        end
    end

    local function tap(tx, ty)
        if phase == "over" then return end
        local P = s.players[1]
        local hcw, hch, pos = handLayout(G.bw, G.bh)
        local hit
        for i = #P.hand, 1, -1 do
            local p = pos[i]
            if tx >= p.x and tx < p.x + hcw and ty >= p.y - 30 and ty < p.y + hch then hit = { "hand", i } break end
        end
        if not hit then
            for k = 1, 3 do
                local x0, y0 = tablePos(G.bw, k)
                if tx >= x0 and tx < x0 + TCW and ty >= y0 and ty < y0 + TCH + 22 then hit = { "table", k } end
            end
        end
        if not hit then return end
        if phase == "swap" then
            swapPick = swapPick or {}
            if hit[1] == "hand" then swapPick.hand = swapPick.hand ~= hit[2] and hit[2] or nil
            elseif P.up[hit[2]] then swapPick.up = swapPick.up ~= hit[2] and hit[2] or nil end
            if swapPick.hand and swapPick.up then
                P.hand[swapPick.hand], P.up[swapPick.up] = P.up[swapPick.up], P.hand[swapPick.hand]
                R.sort(P.hand)
                swapPick = nil
            end
            G.redraw()
            return
        end
        if s.turn ~= 1 then return end
        local src = R.source(s, 1)
        if src == "down" then
            if hit[1] == "table" and P.down[hit[2]] and not P.up[hit[2]] then sel = {}; doFlip(1, hit[2]) end
            return
        end
        local i
        if src == "hand" and hit[1] == "hand" then i = hit[2]
        elseif src == "up" and hit[1] == "table" and P.up[hit[2]] then i = hit[2] end
        if not i then
            if src == "hand" and hit[1] == "table" then status(); G.set("Play your hand first; the table cards come after") end
            return
        end
        if sel[i] then
            -- tapping a raised card again plays the selection
            local idx = selection()
            if idx then sel = {}; return doPlay(1, idx) end
            sel[i] = nil
        else
            local list = src == "hand" and P.hand or P.up
            for j in pairs(sel) do if not list[j] or list[j].r ~= list[i].r then sel = {} break end end
            sel[i] = true
        end
        local _, why = selection()
        status(); if why then G.set(why) end
        G.redraw()
    end

    local function start()
        if phase ~= "swap" then return end
        phase, swapPick = "play", nil
        s.turn = R.first(s)
        msg = who(s.turn) .. (s.turn == 1 and " start" or " starts") .. " (lowest card)"
        advance()
    end
    local function playBtn()
        if phase == "swap" then return start() end
        if phase ~= "play" or s.turn ~= 1 then return end
        if R.source(s, 1) == "down" then return G.set("Tap one of your blind cards to flip it") end
        local idx, why = selection()
        if idx then sel = {}; return doPlay(1, idx) end
        G.set(why or "Tap the cards to play first")
    end
    local function pickBtn()
        if phase ~= "play" or s.turn ~= 1 then return end
        if #s.pile == 0 then return G.set("The pile is empty: play any card") end
        if canAny() and R.source(s, 1) ~= "down" then
            return K.confirm("You could still play. Pick up the pile anyway?", function() sel = {}; doPick(1) end, "Pick up")
        end
        sel = {}; doPick(1)
    end
    newGame()
    G = K.game{ title = "Palace", color = K.rgb(0x7A, 0x2A, 0x4A), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "Play / Start", callback = playBtn },
          { text = "Pick up", callback = pickBtn },
          { text = "New game…", callback = function()
              K.choose("New game", { "Against 1 player", "Against 2 players", "Against 3 players", "Statistics" }, function(i)
                  if i == 4 then return K.info(string.format("Games %d · won %d · last %d", stats.games, stats.wins, stats.last)) end
                  nOpp = i; st:saveSetting("opponents", i); st:flush()
                  newGame(); status(); G.redraw(true)
              end)
          end } } } }
    status(); G.show()
end
