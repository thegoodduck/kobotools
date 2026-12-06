-- Pinochle for two: tricks and melds against the computer, first to 1000
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("pinochle")
    local GOAL = 1000
    local record = st:readSetting("record") or { w = 0, l = 0 }
    local GS, busy, msg, lastTrick
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local S = K.SUITS

    local function cardName(c) return R.NAME[c.r] .. S[c.s] end
    local function allOf(p)
        local t = {}
        for _, c in ipairs(GS.hands[p]) do t[#t + 1] = c end
        for _, c in ipairs(GS.tbl[p]) do t[#t + 1] = c end
        return t
    end
    local function strict() return #GS.stock == 0 end
    local function status()
        if not GS then return end
        if GS.phase == "result" or GS.phase == "over" then
            return G.set(string.format("You %d · Computer %d  (to %d)", GS.score[1], GS.score[2], GOAL))
        end
        G.set(string.format("Trump %s · You %d+%d · Computer %d+%d · stock %d", S[GS.trump], GS.score[1], GS.pts[1] + GS.cnt[1],
            GS.score[2], GS.pts[2] + GS.cnt[2], #GS.stock))
    end
    local function save()
        if not GS or busy then return end
        st:saveSetting("record", record); st:flush()
    end

    local function startHand()
        local d = R.deck()
        GS.hands, GS.tbl = { {}, {} }, { {}, {} }
        for _ = 1, 12 do table.insert(GS.hands[1], table.remove(d)); table.insert(GS.hands[2], table.remove(d)) end
        local up = table.remove(d)
        GS.trump = up.s
        table.insert(d, 1, up) -- the turn-up is drawn last
        GS.stock = d
        GS.pts, GS.cnt, GS.log = { 0, 0 }, { 0, 0 }, { {}, {} }
        GS.trick, GS.tricks = {}, 0
        R.sort(GS.hands[1])
        GS.dealer = 3 - (GS.dealer or 2)
        GS.leader = 3 - GS.dealer
        GS.turn = GS.leader
        GS.phase = "play"
        lastTrick = nil
        msg = (GS.leader == 1) and "Your lead: tap a card" or nil
        if up.r == 9 then
            GS.pts[GS.dealer] = GS.pts[GS.dealer] + 10
            table.insert(GS.log[GS.dealer], "Dix turned up +10")
            msg = (GS.dealer == 1 and "The turn-up is the dix: +10 to you. " or "The turn-up is the dix: +10 to the computer. ") .. (msg or "")
        end
    end
    local function newGame()
        GS = { score = { 0, 0 } }
        startHand()
    end

    local step
    local function remove(p, c)
        for i, x in ipairs(GS.hands[p]) do if x == c then table.remove(GS.hands[p], i) return end end
        for i, x in ipairs(GS.tbl[p]) do if x == c then table.remove(GS.tbl[p], i) return end end
    end
    -- can p swap the dix (9 of trumps, in hand) for the turn-up?
    local function dixSwap(p)
        local up = GS.stock[1]
        if #GS.stock < 2 or not up or up.r == 9 or up.s ~= GS.trump then return nil end
        for _, c in ipairs(GS.hands[p]) do if c.r == 9 and c.s == GS.trump and not c.used.B then return c end end
    end
    local function doSwap(p, nine)
        local up = GS.stock[1]
        remove(p, nine)
        GS.stock[1] = nine
        nine.used = {}
        table.insert(GS.hands[p], up)
        GS.pts[p] = GS.pts[p] + 10
        table.insert(GS.log[p], "Dix exchanged for " .. cardName(up) .. " +10")
    end
    local function finishHand()
        local s = GS.score
        for p = 1, 2 do s[p] = s[p] + GS.pts[p] + GS.cnt[p] end
        GS.phase = "result"
        if s[1] >= GOAL or s[2] >= GOAL then
            GS.phase = "over"
            -- both over: the one who took the last trick... simpler: the higher total wins
            GS.winner = (s[1] >= s[2]) and 1 or 2
            if GS.winner == 1 then record.w = record.w + 1 else record.l = record.l + 1 end
            st:saveSetting("record", record); st:flush()
        end
        msg = nil
        status(); G.redraw(true)
    end
    local function draw(w)
        table.insert(GS.hands[w], table.remove(GS.stock))
        table.insert(GS.hands[3 - w], table.remove(GS.stock))
        R.sort(GS.hands[1])
        if #GS.stock == 0 then
            -- the melds go back into the hands for the last twelve tricks
            for p = 1, 2 do
                for _, c in ipairs(GS.tbl[p]) do table.insert(GS.hands[p], c) end
                GS.tbl[p] = {}
            end
            R.sort(GS.hands[1])
            msg = "The stock is gone: now follow suit and win the trick if you can"
        end
        GS.leader, GS.turn, GS.phase = w, w, "play"
        if w == 1 and not msg then msg = "Your lead" end
        status(); G.redraw()
        step()
    end
    local function afterTrick(w)
        if #GS.stock == 0 then
            GS.leader, GS.turn = w, w
            if #GS.hands[1] == 0 then
                GS.cnt[w] = GS.cnt[w] + 10
                return finishHand()
            end
            msg = (w == 1) and "You won the trick: your lead" or "The computer won the trick"
            status(); G.redraw(); return step()
        end
        if w == 2 then
            local m = R.chooseMeld(GS.trump, GS.hands[2], GS.tbl[2])
            local nine = dixSwap(2)
            if m and not (nine and m.kind.points <= 10) then
                GS.pts[2] = GS.pts[2] + R.meld(m, GS.hands[2], GS.tbl[2])
                table.insert(GS.log[2], m.kind.name .. " +" .. m.kind.points)
                msg = "The computer won and melds " .. m.kind.name .. " +" .. m.kind.points
            elseif nine then
                doSwap(2, nine)
                msg = "The computer won and swaps the dix for the turn-up +10"
            else
                msg = "The computer won the trick"
            end
            return draw(2)
        end
        -- you won: meld (Meld… button) or tap the table to draw
        local av = R.available(GS.trump, GS.hands[1], GS.tbl[1])
        if #av == 0 and not dixSwap(1) then msg = "You won the trick"; return draw(1) end
        GS.phase = "meld"
        msg = "You won! Tap Meld… to meld, or tap the table to draw without melding"
        status(); G.redraw()
    end
    local function play(p, c)
        remove(p, c)
        GS.trick[#GS.trick + 1] = { p = p, c = c }
        if #GS.trick == 1 then
            GS.turn = 3 - p
            msg = nil
            status(); G.redraw()
            return step()
        end
        local a, b = GS.trick[1], GS.trick[2]
        local w = R.beats(b.c, a.c, GS.trump) and b.p or a.p
        GS.cnt[w] = GS.cnt[w] + R.counter(a.c) + R.counter(b.c)
        GS.tricks = GS.tricks + 1
        busy = true
        status(); G.redraw()
        UIManager:scheduleIn(1.3, function()
            busy = false
            if not GS or GS.phase ~= "play" then return end
            lastTrick = { { a.p, a.c.r, a.c.s }, { b.p, b.c.r, b.c.s }, w }
            GS.trick = {}
            afterTrick(w)
        end)
    end
    function step()
        if not GS or GS.phase ~= "play" or busy or GS.turn ~= 2 then return end
        busy = true
        UIManager:scheduleIn(0.8, function()
            busy = false
            if not GS or GS.phase ~= "play" or GS.turn ~= 2 then return end
            local led = GS.trick[1] and GS.trick[1].c
            local c = R.choose(allOf(2), led, GS.trump, strict())
            play(2, c)
        end)
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w, h)
        local L = {}
        L.hw, L.hh = 116, 166
        L.hy = h - L.hh - 8
        L.tw, L.th = 92, 130
        L.ty = L.hy - L.th - 20
        L.cy = 8              -- computer hand row
        L.cw, L.ch = 56, 80
        L.my = L.cy + L.ch + 14 -- computer melds
        L.mw, L.mh = 78, 110
        L.midY = L.my + L.mh + 20
        L.midH = L.ty - 30 - L.midY
        return L
    end
    local function rowXs(n, w, cw, maxStep)
        local step = n > 1 and math.min(maxStep, math.floor((w - 40 - cw) / (n - 1))) or 0
        local total = cw + step * math.max(0, n - 1)
        local x0 = math.floor((w - total) / 2)
        local xs = {}
        for i = 1, n do xs[i] = x0 + (i - 1) * step end
        return xs, step
    end
    local function legalSet()
        if GS.phase ~= "play" or GS.turn ~= 1 or busy then return nil end
        local led = GS.trick[1] and GS.trick[1].c
        local set = {}
        for _, c in ipairs(R.legal(allOf(1), led, GS.trump, strict())) do set[c] = true end
        return set
    end
    local function panel(bb, x, y, w, lines)
        local ph = 60 + #lines * 46
        local py = y + 230
        K.rbox(bb, x + 50, py, w - 100, ph, K.WHITE, INK, 3, 20)
        for i, l in ipairs(lines) do
            K.drawText(bb, l[1], l[2] or 30, x + 60, py + 20 + (i - 1) * 46, w - 120, 46, l[3] or INK, l[4])
        end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        if not GS then return end
        local L = geo(w, h)
        local light = K.rgb(0xE8, 0xF0, 0xE0)
        if GS.phase == "result" or GS.phase == "over" then
            local lines = {}
            lines[#lines + 1] = { GS.phase == "over" and ((GS.winner == 1) and "You win the game! ★" or "The computer wins the game") or "Hand over", 38, GS.phase == "over" and K.C.red or INK, true }
            for p = 1, 2 do
                lines[#lines + 1] = { string.format("%s: melds %d + counters %d = %d", p == 1 and "You" or "Computer", GS.pts[p], GS.cnt[p], GS.pts[p] + GS.cnt[p]), 28 }
            end
            lines[#lines + 1] = { string.format("Game: You %d · Computer %d (to %d)", GS.score[1], GS.score[2], GOAL), 30, INK, true }
            if GS.phase == "over" then lines[#lines + 1] = { string.format("Games won %d · lost %d", record.w, record.l), 26 } end
            lines[#lines + 1] = { GS.phase == "over" and "Tap for a new game" or "Tap for the next hand", 28, K.C.blue, true }
            return panel(bb, x, y, w, lines)
        end
        -- computer: hand backs and melds
        local xs = rowXs(#GS.hands[2], w, L.cw, 40)
        for _, cx in ipairs(xs) do K.card(bb, x + cx, y + L.cy, L.cw, L.ch, 1, 1, false) end
        K.drawTextL(bb, "Computer", 22, x + 14, y + L.cy + L.ch - 20, light, true)
        if #GS.tbl[2] > 0 then
            local mx = rowXs(#GS.tbl[2], w, L.mw, 82)
            for i, c in ipairs(GS.tbl[2]) do K.card(bb, x + mx[i], y + L.my, L.mw, L.mh, c.r, c.s, true) end
        else
            K.drawText(bb, "computer's melds go here", 22, x, y + L.my, w, L.mh, K.rgb(0x60, 0xA0, 0x70))
        end
        -- the stock and the turn-up
        local sx, sy = x + 30, y + L.midY + 20
        if #GS.stock > 0 then
            local up = GS.stock[1]
            K.card(bb, sx + 70, sy, 110, 154, up.r, up.s, true)
            if #GS.stock > 1 then K.card(bb, sx, sy + 30, 110, 154, 1, 1, false) end
            K.drawText(bb, (#GS.stock) .. " left", 24, sx, sy + 190, 180, 34, light, true)
        else
            K.drawText(bb, "Trump " .. S[GS.trump], 30, sx, sy + 40, 180, 50, light, true)
        end
        -- the trick
        local tx = x + math.floor(w / 2) - 55
        for _, t in ipairs(GS.trick) do
            local ty = (t.p == 2) and (y + L.midY) or (y + L.midY + 70)
            local ox = (t.p == 2) and -40 or 40
            K.card(bb, tx + ox, ty, 110, 154, t.c.r, t.c.s, true)
        end
        if msg then
            K.drawText(bb, msg, 24, x + 10, y + L.ty - 34, w - 20, 32, K.C.lyellow, true)
        end
        -- your melds (playable) and hand
        local set = legalSet()
        if #GS.tbl[1] > 0 then
            local mx = rowXs(#GS.tbl[1], w, L.tw, 98)
            for i, c in ipairs(GS.tbl[1]) do
                K.card(bb, x + mx[i], y + L.ty, L.tw, L.th, c.r, c.s, true, set and set[c] and GS.trick[1] ~= nil and strict())
            end
        else
            K.drawText(bb, "your melds go here", 22, x, y + L.ty, w, L.th, K.rgb(0x60, 0xA0, 0x70))
        end
        local hx = rowXs(#GS.hands[1], w, L.hw, 84)
        for i, c in ipairs(GS.hands[1]) do
            local lift = (set and set[c] and GS.trick[1] and strict()) and -14 or 0
            K.card(bb, x + hx[i], y + L.hy + lift, L.hw, L.hh, c.r, c.s, true)
            if set and not set[c] then
                -- greyed: not playable now
                K.fill(bb, x + hx[i] + 3, y + L.hy + L.hh - 18, (i < #GS.hands[1]) and (hx[i + 1] - hx[i]) or L.hw - 6, 12, K.rgb(0xB0, 0xB0, 0xB0))
            end
        end
    end
    local function hitRow(list, xs, step, cw, tx)
        for i = #list, 1, -1 do
            local right = (i == #list) and (xs[i] + cw) or (xs[i] + step)
            if tx >= xs[i] and tx < right then return list[i] end
        end
    end
    local function tap(tx, ty)
        if not GS or busy then return end
        if GS.phase == "result" then startHand(); status(); G.redraw(true); return step() end
        if GS.phase == "over" then newGame(); status(); G.redraw(true); return step() end
        if GS.phase == "meld" then msg = nil; return draw(1) end
        if GS.turn ~= 1 then return end
        local L = geo(G.bw, G.bh)
        local c
        if ty >= L.hy - 16 then
            local xs, step = rowXs(#GS.hands[1], G.bw, L.hw, 84)
            c = hitRow(GS.hands[1], xs, step, L.hw, tx)
        elseif ty >= L.ty and ty < L.ty + L.th then
            local xs, step = rowXs(#GS.tbl[1], G.bw, L.tw, 98)
            c = hitRow(GS.tbl[1], xs, step, L.tw, tx)
        end
        if not c then return end
        local set = legalSet()
        if not set[c] then
            msg = "Follow suit and beat the card if you can; if you can't follow, trump it"
            return G.redraw()
        end
        play(1, c)
    end

    local function meldMenu()
        if not GS or GS.phase ~= "meld" then
            return K.info("You can meld once, right after you win a trick, while the stock lasts.")
        end
        local av = R.available(GS.trump, GS.hands[1], GS.tbl[1])
        local names, acts = {}, {}
        for _, m in ipairs(av) do
            local cs = {}
            for _, c in ipairs(m.cards) do cs[#cs + 1] = cardName(c) end
            names[#names + 1] = string.format("%s  +%d   (%s)", m.kind.name, m.kind.points, table.concat(cs, " "))
            acts[#acts + 1] = function()
                GS.pts[1] = GS.pts[1] + R.meld(m, GS.hands[1], GS.tbl[1])
                table.insert(GS.log[1], m.kind.name .. " +" .. m.kind.points)
                msg = "You meld " .. m.kind.name .. " +" .. m.kind.points
            end
        end
        local nine = dixSwap(1)
        if nine then
            names[#names + 1] = "Swap the dix (9" .. S[GS.trump] .. ") for the turn-up " .. cardName(GS.stock[1]) .. "  +10"
            acts[#acts + 1] = function() doSwap(1, nine); msg = "Dix exchanged +10" end
        end
        names[#names + 1] = "No meld: just draw"
        acts[#acts + 1] = function() msg = nil end
        K.choose("Meld (one per trick won)", names, function(i)
            if not GS or GS.phase ~= "meld" then return end
            acts[i]()
            draw(1)
        end)
    end

    G = K.game{ title = "Pinochle", color = K.rgb(0x10, 0x50, 0x30), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "pinochle",
            get = function()
                if not GS then return nil end
                if busy or #GS.trick > 0 then return false end
                if GS.phase == "over" then return nil end
                return { gs = GS }
            end,
            set = function(t)
                local g = t.gs
                if type(g) ~= "table" or type(g.hands) ~= "table" or type(g.score) ~= "table" or not g.trump then return false end
                GS = g
                GS.trick = {}
                busy, msg, lastTrick = false, nil, nil
                if GS.phase == "play" and GS.turn == 1 then msg = "Your turn" end
            end },
        rows = { {
            { text = "Meld…", callback = meldMenu },
            { text = "Last trick", callback = function()
                if not lastTrick then return K.info("No trick played yet this hand.") end
                local a, b = lastTrick[1], lastTrick[2]
                local function nm(e) return (e[1] == 1 and "You" or "Computer") .. ": " .. R.NAME[e[2]] .. S[e[3]] end
                K.info(nm(a) .. "\n" .. nm(b) .. "\n" .. (lastTrick[3] == 1 and "You" or "The computer") .. " took it.")
            end },
            { text = "Score", callback = function()
                if not GS then return end
                local t = {}
                for p = 1, 2 do
                    t[#t + 1] = (p == 1 and "Your" or "Computer's") .. " melds this hand: " .. (#GS.log[p] > 0 and table.concat(GS.log[p], ", ") or "none")
                end
                t[#t + 1] = string.format("Counters taken: you %d, computer %d", GS.cnt[1], GS.cnt[2])
                t[#t + 1] = string.format("Game: you %d, computer %d (to %d)", GS.score[1], GS.score[2], GOAL)
                t[#t + 1] = string.format("Games won %d, lost %d", record.w, record.l)
                K.info(table.concat(t, "\n\n"), 10)
            end },
            { text = "New game", callback = function()
                K.confirm("Abandon this game and start a new one?", function() busy = false; newGame(); status(); G.redraw(true); step() end)
            end },
        } } }
    if not GS then newGame() end
    status()
    G.show()
    step()
end
