-- Minibridge: bridge without the bidding. Count points, the stronger side declares, then play the hand
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("minibridge")
    local tally = st:readSetting("tally") or { ns = 0, ew = 0, deals = 0, made = 0, declared = 0 }
    local NAMES = { "South", "West", "North", "East" }
    local RN = { [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
    local STRAIN = { "♠", "♥", "♦", "♣", "NT" }
    local SNAME = { "spades", "hearts", "diamonds", "clubs", "no trumps" }
    -- GS: the deal. phase = "intro" | "contract" | "play" | "result"
    local GS, busy, msg, lastTrick
    local G

    local function rn(r) return RN[r] or tostring(r) end
    local function cardText(c) return rn(c.r) .. K.SUITS[c.s] end
    local function contractText() return GS.level .. STRAIN[GS.strain] .. " by " .. NAMES[GS.declarer] end
    local function nsDeclares() return R.side(GS.declarer) == 1 end
    -- hands you play: South always, North too when your side declares
    local function yours(p) return p == 1 or (p == 3 and nsDeclares()) end
    local function visible(p)
        if p == 1 then return true end
        if GS.phase == "contract" or GS.phase == "intro" then return p == 3 and GS.declarer and nsDeclares() and GS.phase == "contract" end
        if p == 3 and nsDeclares() then return true end
        return GS.dummyShown and p == GS.dummy
    end
    local function status()
        if not GS then return end
        if GS.phase == "intro" then return G.set(string.format("Deal %d · count the points", tally.deals + 1)) end
        if GS.phase == "contract" then return G.set(NAMES[GS.declarer] .. " declares · choose the contract") end
        G.set(string.format("%s · NS %d · EW %d tricks", contractText(), GS.tricks[1], GS.tricks[2]))
    end

    -- ---------------------------------------------------------------- dealing
    local function newDeal()
        local hands, d, h
        for _ = 1, 20 do
            hands = R.deal()
            d, h = R.declarer(hands)
            if d then break end
        end
        GS = { hands = hands, hcp = h, declarer = d, dummy = R.partner(d), phase = "intro", played = {}, trick = {},
            tricks = { 0, 0 }, dummyShown = false, partnerLed = {}, deal = tally.deals + 1 }
        GS.vul = R.vul(GS.deal, R.side(d))
        msg, lastTrick = nil, nil
    end
    local G2 -- the rules' view of the game
    local function view()
        return { hands = GS.hands, played = GS.played, trick = GS.trick, trump = GS.strain, declarer = GS.declarer,
            dummy = GS.dummy, dummyShown = GS.dummyShown, partnerLed = GS.partnerLed }
    end

    local step -- forward
    local function startPlay()
        GS.phase = "play"
        GS.leader = R.nextP(GS.declarer)
        GS.turn = GS.leader
        GS.trick = {}
        status()
        step()
    end
    local function chooseContract()
        local d = GS.declarer
        local a, b = GS.hands[d], GS.hands[R.partner(d)]
        local La, Lb = R.lengths(a), R.lengths(b)
        local H = R.hcp(a) + R.hcp(b)
        local sl, ss = R.autoContract(GS.hands, d)
        local opts = {}
        for s = 1, 4 do opts[s] = string.format("%s  %s — %d cards together%s", STRAIN[s], SNAME[s], La[s] + Lb[s], ss == s and "  ★" or "") end
        opts[5] = "NT  no trumps" .. (ss == 5 and "  ★" or "")
        K.choose(string.format("Trumps? (%d points together; ★ = suggested)", H), opts, function(s)
            local lv = {}
            local gameAt = s == 5 and 3 or ((s == 1 or s == 2) and 4 or 5)
            for l = 1, 7 do
                local tag = l == 6 and "  small slam" or (l == 7 and "  grand slam" or (l >= gameAt and "  game" or ""))
                lv[l] = string.format("%d%s — make %d tricks%s%s", l, STRAIN[s], l + 6, tag, (s == ss and l == sl) and "  ★" or "")
            end
            K.choose("Contract", lv, function(l)
                GS.level, GS.strain = l, s
                startPlay()
            end)
        end)
    end
    local function afterIntro()
        if nsDeclares() then
            GS.phase = "contract"
            status(); G.redraw(true)
            chooseContract()
        else
            GS.level, GS.strain = R.autoContract(GS.hands, GS.declarer)
            msg = NAMES[GS.declarer] .. " declares " .. GS.level .. STRAIN[GS.strain] .. ". You defend with North."
            startPlay()
        end
    end

    -- ---------------------------------------------------------------- play
    local function finishDeal()
        local d = GS.declarer
        local side = R.side(d)
        local got = GS.tricks[side]
        local pts, ok = R.score(GS.level, GS.strain, got, GS.vul)
        GS.result = { got = got, pts = pts, made = ok }
        if side == 1 then
            if pts > 0 then tally.ns = tally.ns + pts else tally.ew = tally.ew - pts end
            tally.declared = tally.declared + 1
            if ok then tally.made = tally.made + 1 end
        else
            if pts > 0 then tally.ew = tally.ew + pts else tally.ns = tally.ns - pts end
        end
        tally.deals = tally.deals + 1
        st:saveSetting("tally", tally); st:flush()
        GS.phase = "result"
        status(); G.redraw(true)
    end
    local function playCard(p, c)
        local h = GS.hands[p]
        for i, x in ipairs(h) do if x == c then table.remove(h, i) break end end
        GS.trick[#GS.trick + 1] = { who = p, card = c }
        if #GS.trick == 1 and R.side(p) ~= R.side(GS.declarer) then GS.partnerLed[R.partner(p)] = c.s end
        if #GS.trick == 1 and not GS.dummyShown then GS.dummyShown = true end
        msg = nil
        if #GS.trick == 4 then
            local w = GS.trick[R.winner(GS.trick, GS.strain)].who
            GS.tricks[R.side(w)] = GS.tricks[R.side(w)] + 1
            busy = true
            status(); G.redraw()
            UIManager:scheduleIn(1.4, function()
                busy = false
                if not GS or GS.phase ~= "play" then return end
                lastTrick = GS.trick
                for _, t in ipairs(GS.trick) do GS.played[#GS.played + 1] = t.card end
                GS.trick = {}
                GS.leader, GS.turn = w, w
                if #GS.played == 52 then return finishDeal() end
                status()
                local full = #GS.played % 16 == 0
                G.redraw(full)
                step()
            end)
            return
        end
        GS.turn = R.nextP(p)
        status(); G.redraw()
        step()
    end
    function step()
        if GS.phase ~= "play" or busy or #GS.trick == 4 then return end
        local p = GS.turn
        if yours(p) then
            if p == 3 then msg = (GS.dummy == 3 and "Play from dummy (North)" or "Play North's card") .. (#GS.trick == 0 and ": your lead" or "")
            else msg = (#GS.trick == 0) and "Your lead" or "Your turn" end
            G.redraw()
            return
        end
        busy = true
        UIManager:scheduleIn(0.7, function()
            busy = false
            if not GS or GS.phase ~= "play" then return end
            -- the declarer plays the dummy's cards; every player sees the dummy after the lead
            local c = R.choose(view(), p)
            playCard(p, c)
        end)
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w, h)
        local L = { cw = 76, ch = 112, nY = 0, sH = 150 }
        L.sY = h - L.sH - 4
        L.cx = math.floor(w / 2)
        L.tY = 300 -- centre of the trick area
        L.tw, L.th = 100, 140
        L.sideW = 250
        return L
    end
    local FELT = K.C.felt
    local function handXs(n, w, cw)
        local step = n > 1 and math.min(cw + 2, math.floor((w - cw) / (n - 1))) or 0
        local total = cw + step * (n - 1)
        local x0 = math.floor((w - total) / 2)
        return x0, step
    end
    local function drawHand(bb, x, y, w, p, L, ch)
        local h = GS.hands[p]
        local x0, stp = handXs(#h, w, L.cw)
        local myTurn = GS.phase == "play" and GS.turn == p and yours(p) and not busy
        for i, c in ipairs(h) do
            local legal = not myTurn or R.isLegal(h, GS.trick, c)
            local yy = y + ((myTurn and legal) and 0 or 14)
            K.card(bb, x + x0 + (i - 1) * stp, yy, L.cw, ch, c.r == 14 and 1 or c.r, c.s, true, false)
            if myTurn and not legal then
                -- dim cards you can't play
                for k = 0, ch - 1, 4 do K.fill(bb, x + x0 + (i - 1) * stp + 4, yy + k, L.cw - 8, 1, K.rgb(0xB0, 0xB0, 0xB0)) end
            end
        end
    end
    local function suitLines(bb, x, y, p, label, col)
        K.drawTextL(bb, label, 26, x, y, col or K.WHITE, true)
        local S = { {}, {}, {}, {} }
        for _, c in ipairs(GS.hands[p]) do table.insert(S[c.s], rn(c.r)) end
        for i, s in ipairs({ 1, 2, 4, 3 }) do
            local t = K.SUITS[s] .. " " .. (#S[s] > 0 and table.concat(S[s], " ") or "—")
            K.drawTextL(bb, t, 30, x, y + 40 + (i - 1) * 46, (s == 2 or s == 3) and K.C.lred or K.WHITE, true)
        end
    end
    local function paintPanel(bb, x, y, w, h, lines, foot)
        K.rbox(bb, x + 40, y + 150, w - 80, 120 + #lines * 56, K.WHITE, K.BLACK, 4, 20)
        for i, l in ipairs(lines) do
            K.drawText(bb, l[1], l[2] or 32, x + 40, y + 160 + (i - 1) * 56, w - 80, 56, l[3] or K.BLACK, l[4])
        end
        K.drawText(bb, foot, 28, x + 40, y + 170 + #lines * 56, w - 80, 60, K.C.blue, true)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, FELT)
        if not GS then return end
        local L = geo(w, h)
        if GS.phase == "intro" then
            local hc = GS.hcp
            local lines = {
                { string.format("Deal %d · %s", GS.deal, GS.vul and "declarers vulnerable" or "not vulnerable"), 28 },
                { string.format("South (you) %d · North %d  =  %d", hc[1], hc[3], hc[1] + hc[3]), 32, K.BLACK, true },
                { string.format("West %d · East %d  =  %d", hc[2], hc[4], hc[2] + hc[4]), 32, K.BLACK, true },
                { (nsDeclares() and "Your side" or "East–West") .. " has more points: " .. NAMES[GS.declarer] .. " declares.", 30 },
                { nsDeclares() and "You play both hands; North's goes face up." or "You defend with North (the computer).", 26 },
            }
            paintPanel(bb, x, y, w, h, lines, "Tap to go on")
            drawHand(bb, x, y + L.sY, w, 1, L, L.sH)
            return
        end
        if GS.phase == "result" then
            local r = GS.result
            local need = GS.level + 6
            local who = nsDeclares() and "You" or NAMES[GS.declarer]
            local lines = {
                { contractText() .. (GS.vul and " (vulnerable)" or ""), 34, K.BLACK, true },
                { string.format("%s took %d tricks: %s", who, r.got, r.made and (r.got == need and "made exactly" or ("made with " .. (r.got - need) .. " over")) or ((need - r.got) .. " down")), 30 },
                { string.format("%s %+d", R.side(GS.declarer) == 1 and "North–South" or "East–West", r.pts), 34, r.pts > 0 and K.C.green or K.C.red, true },
                { string.format("Total: North–South %d · East–West %d", tally.ns, tally.ew), 30 },
                { string.format("Your contracts made: %d of %d", tally.made, tally.declared), 26 },
            }
            paintPanel(bb, x, y, w, h, lines, "Tap for the next deal")
            return
        end
        -- North
        if visible(3) then
            drawHand(bb, x, y + L.nY, w, 3, L, L.ch)
        else
            K.drawText(bb, string.format("North%s · %d cards", R.side(GS.declarer) == 1 and "" or " (partner)", #GS.hands[3]), 26, x, y + 40, w, 40, K.WHITE, true)
        end
        -- West and East
        for _, p in ipairs({ 2, 4 }) do
            local sx = p == 2 and x + 14 or x + w - L.sideW
            local label = NAMES[p] .. (p == GS.declarer and " · declarer" or (p == GS.dummy and " · dummy" or ""))
            local col = (GS.turn == p and GS.phase == "play") and K.C.yellow or K.WHITE
            if visible(p) then suitLines(bb, sx, y + 170, p, label, col)
            else
                K.drawTextL(bb, label, 26, sx, y + 170, col, true)
                K.card(bb, sx + 20, y + 215, 70, 100, 1, 1, false)
                K.drawTextL(bb, #GS.hands[p] .. " cards", 24, sx + 100, y + 250, K.WHITE)
            end
        end
        -- the trick
        local pos = { [1] = { 0, 1 }, [2] = { -1, 0 }, [3] = { 0, -1 }, [4] = { 1, 0 } }
        for _, t in ipairs(GS.trick) do
            local d = pos[t.who]
            local px = x + L.cx - L.tw / 2 + d[1] * 120
            local py = y + L.tY - L.th / 2 + d[2] * 110
            K.card(bb, math.floor(px), math.floor(py), L.tw, L.th, t.card.r == 14 and 1 or t.card.r, t.card.s, true, false)
        end
        if #GS.trick == 4 then
            local w2 = GS.trick[R.winner(GS.trick, GS.strain)]
            local d = pos[w2.who]
            K.border(bb, math.floor(x + L.cx - L.tw / 2 + d[1] * 120) - 5, math.floor(y + L.tY - L.th / 2 + d[2] * 110) - 5, L.tw + 10, L.th + 10, 5, K.C.yellow, 14)
        end
        -- whose turn / messages
        local info = msg or (GS.phase == "play" and (NAMES[GS.turn] .. (yours(GS.turn) and "" or " is playing…")) or "")
        K.drawText(bb, info, 30, x, y + 540, w, 50, K.C.lyellow, true)
        K.drawText(bb, string.format("Contract %s · need %d tricks · %s", GS.level and (GS.level .. STRAIN[GS.strain]) or "—", (GS.level or 0) + 6,
            STRAIN[GS.strain or 5] == "NT" and "no trumps" or ("trumps " .. STRAIN[GS.strain or 5])), 24, x, y + 600, w, 40, K.WHITE)
        -- South (and its label)
        K.drawTextL(bb, "South (you)" .. (GS.declarer == 1 and " · declarer" or (GS.dummy == 1 and " · dummy" or "")), 24, x + 10, y + L.sY - 70, GS.turn == 1 and K.C.yellow or K.WHITE, true)
        drawHand(bb, x, y + L.sY, w, 1, L, L.sH)
    end

    local function tap(tx, ty)
        if not GS or busy then return end
        local L = geo(G.bw, G.bh)
        if GS.phase == "intro" then return afterIntro() end
        if GS.phase == "contract" then return chooseContract() end
        if GS.phase == "result" then newDeal(); status(); return G.redraw(true) end
        local p = GS.turn
        if not yours(p) then return end
        local y0, ch
        if p == 1 then y0, ch = L.sY, L.sH else y0, ch = L.nY, L.ch end
        if ty < y0 or ty > y0 + ch + 14 then
            if p == 3 then msg = "It's North's turn: tap a card at the top" elseif p == 1 then msg = "Your turn: tap a card at the bottom" end
            return G.redraw()
        end
        local h = GS.hands[p]
        local x0, stp = handXs(#h, G.bw, L.cw)
        local i = math.floor((tx - x0) / stp) + 1
        if tx > x0 + stp * (#h - 1) then i = #h end
        if i < 1 or i > #h then return end
        local c = h[i]
        if not R.isLegal(h, GS.trick, c) then
            msg = "Follow suit: play a " .. ({ "spade", "heart", "diamond", "club" })[GS.trick[1].card.s]
            return G.redraw()
        end
        playCard(p, c)
    end

    -- ---------------------------------------------------------------- saving
    G = K.game{ title = "Minibridge", color = FELT, paint = paint, tap = tap, on_close = on_close,
        keep = { app = "minibridge",
            get = function()
                if GS and GS.phase == "result" then return nil end -- counted already: nothing to resume
                if not GS or busy or #GS.trick == 4 then return false end
                return { hands = GS.hands, hcp = GS.hcp, declarer = GS.declarer, phase = GS.phase == "contract" and "intro" or GS.phase,
                    played = GS.played, trick = GS.trick, tricks = GS.tricks, dummyShown = GS.dummyShown, deal = GS.deal, vul = GS.vul,
                    level = GS.level, strain = GS.strain, leader = GS.leader, turn = GS.turn, partnerLed = { GS.partnerLed[1] or 0, GS.partnerLed[2] or 0, GS.partnerLed[3] or 0, GS.partnerLed[4] or 0 } }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 4 or not t.declarer then return false end
                GS = { hands = t.hands, hcp = t.hcp or { 0, 0, 0, 0 }, declarer = t.declarer, dummy = R.partner(t.declarer), phase = t.phase,
                    played = t.played or {}, trick = t.trick or {}, tricks = t.tricks or { 0, 0 }, dummyShown = t.dummyShown and true or false,
                    deal = t.deal or 1, vul = t.vul and true or false, level = t.level, strain = t.strain, leader = t.leader, turn = t.turn, partnerLed = {} }
                for p = 1, 4 do if t.partnerLed and (t.partnerLed[p] or 0) > 0 then GS.partnerLed[p] = t.partnerLed[p] end end
                if GS.phase == "play" and not (GS.level and GS.strain and GS.turn) then GS.phase = "intro" end
                if GS.phase ~= "play" and GS.phase ~= "intro" then GS.phase = "intro" end
            end },
        rows = { {
            { text = "Last trick", callback = function()
                if not lastTrick then return K.info("No trick has finished yet.", 2) end
                local t = {}
                for _, x in ipairs(lastTrick) do t[#t + 1] = NAMES[x.who] .. " " .. cardText(x.card) end
                K.info("Last trick:\n" .. table.concat(t, "\n") .. "\n\nWon by " .. NAMES[lastTrick[R.winner(lastTrick, GS.strain)].who], 6)
            end },
            { text = "Score", callback = function()
                K.info(string.format("Deals played: %d\n\nNorth–South: %d\nEast–West: %d\n\nContracts you declared: %d, made %d",
                    tally.deals, tally.ns, tally.ew, tally.declared, tally.made), 8)
            end },
            { text = "New deal", callback = function()
                if busy then return end
                K.confirm("Throw in this deal and deal again? (It doesn't count.)", function() newDeal(); status(); G.redraw(true) end)
            end },
        } } }
    if not GS then newDeal() end
    status()
    G.show()
    if GS.phase == "play" then step() end
end
