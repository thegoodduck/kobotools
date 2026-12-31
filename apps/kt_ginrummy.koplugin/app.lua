-- Gin Rummy: Classic two-player Gin Rummy against the computer: melds, deadwood, knock and gin
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("ginrummy")
    local scores = st:readSetting("scores") or { 0, 0 }
    -- a damaged score keeps what is readable
    if type(scores) ~= "table" then scores = {} end
    for i = 1, 2 do if type(scores[i]) ~= "number" then scores[i] = 0 end end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okPile(p, lo, hi)
        if type(p) ~= "table" or #p < lo or #p > hi then return false end
        for _, c in ipairs(p) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
        return true
    end
    -- a damaged saved hand is replaced by a new deal instead of stopping the app from opening
    local function okSaved(t)
        if type(t.hands) ~= "table" or not okPile(t.deck, 0, 52) or not okPile(t.discard, 0, 52) or (t.msg ~= nil and type(t.msg) ~= "string") then return false end
        local n = t.phase == "discard" and 11 or 10
        return okPile(t.hands[1], n, n) and okPile(t.hands[2], 10, 10)
    end
    local deck, discard, hands, turn, phase, sel, msg, G
    local function val(c) return c.r > 10 and 10 or c.r end
    local function sortHand(h) table.sort(h, function(a, b) if a.s ~= b.s then return a.s < b.s end return a.r < b.r end) end
    -- best meld partition by brute force over sets/runs (greedy search with backtracking, small hands)
    local function deadwood(h)
        local n = #h
        local best = 1e9
        local used = {}
        local function melds()
            local list = {}
            -- sets
            local byR = {}
            for i, c in ipairs(h) do byR[c.r] = byR[c.r] or {}; table.insert(byR[c.r], i) end
            for _, idx in pairs(byR) do
                if #idx >= 3 then
                    list[#list + 1] = { idx[1], idx[2], idx[3] }
                    if #idx == 4 then list[#list + 1] = idx; list[#list + 1] = { idx[1], idx[2], idx[4] }; list[#list + 1] = { idx[1], idx[3], idx[4] }; list[#list + 1] = { idx[2], idx[3], idx[4] } end
                end
            end
            -- runs
            for i, c in ipairs(h) do
                local run = { i }
                local r = c.r
                while true do
                    local nxt
                    for j, d in ipairs(h) do if d.s == c.s and d.r == r + 1 then nxt = j end end
                    if not nxt then break end
                    run[#run + 1] = nxt; r = r + 1
                    if #run >= 3 then list[#list + 1] = { table.unpack and table.unpack(run) or unpack(run) } end
                end
            end
            return list
        end
        local ML = melds()
        local function rec(k)
            local dw = 0
            for i = 1, n do if not used[i] then dw = dw + val(h[i]) end end
            if dw < best then best = dw end
            for m = k, #ML do
                local ok = true
                for _, i in ipairs(ML[m]) do if used[i] then ok = false break end end
                if ok then
                    for _, i in ipairs(ML[m]) do used[i] = true end
                    rec(m + 1)
                    for _, i in ipairs(ML[m]) do used[i] = nil end
                end
            end
        end
        rec(1)
        return best
    end
    local function deal()
        deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        hands = { {}, {} }
        for _ = 1, 10 do table.insert(hands[1], table.remove(deck)); table.insert(hands[2], table.remove(deck)) end
        sortHand(hands[1])
        discard = { table.remove(deck) }
        turn, phase, sel = 1, "draw", nil
        msg = "Draw from the deck or take the discard"
    end
    local function endHand(who, gin)
        local d1, d2 = deadwood(hands[1]), deadwood(hands[2])
        local pts, winner
        if who == 1 then
            if gin then pts, winner = d2 + 25, 1
            elseif d1 < d2 then pts, winner = d2 - d1, 1
            else pts, winner = d1 - d2 + 25, 2 end
        else
            if gin then pts, winner = d1 + 25, 2
            elseif d2 < d1 then pts, winner = d1 - d2, 2
            else pts, winner = d2 - d1 + 25, 1 end
        end
        scores[winner] = scores[winner] + pts
        st:saveSetting("scores", scores); st:flush()
        local cpuHand = {} for _, c in ipairs(hands[2]) do cpuHand[#cpuHand + 1] = ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[c.r] .. K.SUITS[c.s] end
        K.info(string.format("%s %s!\nYour deadwood %d, computer's %d.\n%s scores %d.\n\nComputer had: %s\n\nTotal: you %d – CPU %d", who == 1 and "You" or "Computer", gin and "go gin" or "knock",
            d1, d2, winner == 1 and "You" or "Computer", pts, table.concat(cpuHand, " "), scores[1], scores[2]), 15)
        if scores[1] >= 100 or scores[2] >= 100 then K.info(scores[1] >= 100 and "You win the game!" or "Computer wins the game.", 6); scores = { 0, 0 }; st:saveSetting("scores", scores); st:flush() end
        deal()
    end
    local function cpuTurn()
        local h = hands[2]
        local top = discard[#discard]
        local before = deadwood(h)
        table.insert(h, top)
        local took = false
        -- take discard if it helps after discarding the worst card
        local bestIdx, bestDw = nil, 1e9
        for i = 1, #h do local c = table.remove(h, i); local d = deadwood(h); table.insert(h, i, c); if d < bestDw then bestIdx, bestDw = i, d end end
        if bestDw < before and bestIdx ~= #h then took = true; table.remove(discard) else table.remove(h) end
        if not took then
            if #deck == 0 then msg = "Deck empty — hand is void"; deal(); G.redraw(true) return end
            table.insert(h, table.remove(deck))
            bestIdx, bestDw = nil, 1e9
            for i = 1, #h do local c = table.remove(h, i); local d = deadwood(h); table.insert(h, i, c); if d < bestDw then bestIdx, bestDw = i, d end end
        end
        local thrown = table.remove(h, bestIdx)
        discard[#discard + 1] = thrown
        local dw = deadwood(h)
        if dw == 0 then G.redraw(); endHand(2, true) return end
        if dw <= 6 then G.redraw(); endHand(2, false) return end
        msg = (took and "Computer took the discard" or "Computer drew from the deck") .. " and threw " .. ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[thrown.r] .. K.SUITS[thrown.s]
        turn, phase = 1, "draw"
        G.redraw()
    end
    local function geo(w) local n = #hands[1]; local cw = math.min(140, math.floor(w / 6)); local step = n > 1 and math.min(cw + 4, math.floor((w - cw) / (n - 1))) or cw; return cw, step end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        K.drawText(bb, string.format("Computer: %d cards", #hands[2]), 28, x, y + 10, w, 40, K.WHITE, true)
        local cw = 160
        K.card(bb, x + w / 2 - cw - 30, y + 100, cw, math.floor(cw * 1.4), 1, 1, false)
        K.drawText(bb, #deck .. " in deck", 24, x + w / 2 - cw - 30, y + 110 + cw * 1.4, cw, 36, K.WHITE)
        local top = discard[#discard]
        if top then K.card(bb, x + w / 2 + 30, y + 100, cw, math.floor(cw * 1.4), top.r, top.s, true) end
        K.drawText(bb, "discard", 24, x + w / 2 + 30, y + 110 + cw * 1.4, cw, 36, K.WHITE)
        K.drawText(bb, msg or "", 28, x, y + 420, w, 50, K.C.lyellow, true)
        K.drawText(bb, "Your deadwood: " .. deadwood(hands[1]), 28, x, y + 470, w, 50, K.WHITE, true)
        local hcw, step = geo(w)
        local hy = y + h - math.floor(hcw * 1.4) - 10
        for i, c in ipairs(hands[1]) do K.card(bb, x + (i - 1) * step, hy - (sel == i and 40 or 0), hcw, math.floor(hcw * 1.4), c.r, c.s, true, sel == i) end
    end
    local function tap(tx, ty)
        if turn ~= 1 then return end
        local cw = 160
        if phase == "draw" and ty > 100 and ty < 100 + cw * 1.4 then
            if tx < G.bw / 2 then if #deck == 0 then msg = "Deck empty"; deal(); G.redraw(true) return end table.insert(hands[1], table.remove(deck)) else table.insert(hands[1], table.remove(discard)) end
            sortHand(hands[1]); phase = "discard"; msg = "Tap a card to select it, tap again to discard"; G.redraw(); return
        end
        if phase ~= "discard" then return end
        local hcw, step = geo(G.bw)
        local hy = G.bh - math.floor(hcw * 1.4) - 50
        if ty < hy then return end
        local i = math.min(#hands[1], math.floor(tx / step) + 1)
        if sel ~= i then sel = i; G.redraw(); return end
        discard[#discard + 1] = table.remove(hands[1], i)
        sel = nil
        turn = 2; msg = "Computer's turn…"; G.redraw()
        require("ui/uimanager"):scheduleIn(1, cpuTurn)
    end
    deal()
    G = K.game{ keep = { app = "ginrummy",
        get = function() if turn ~= 1 then return false end return { deck = deck, discard = discard, hands = hands, phase = phase, msg = msg } end,
        set = function(t) if not okSaved(t) then return false end deck, discard, hands, turn, phase, sel, msg = t.deck, t.discard, t.hands, 1, t.phase == "discard" and "discard" or "draw", nil, t.msg end },
        title = "Gin Rummy", color = K.C.felt, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Knock", callback = function()
            if turn ~= 1 or phase ~= "discard" or not sel then K.info("Select the card to discard first, then Knock (deadwood ≤ 10 after discarding).") return end
            local c = table.remove(hands[1], sel); local d = deadwood(hands[1])
            if d > 10 then table.insert(hands[1], sel, c); K.info("Deadwood would be " .. d .. " — need 10 or less to knock.") return end
            discard[#discard + 1] = c; sel = nil; endHand(1, d == 0); G.redraw(true) end },
          { text = "New hand", callback = function() deal(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Gin Rummy", "Make melds: sets of 3–4 same rank, or runs of 3+ in one suit. Each turn draw (deck or discard), then discard one. Unmelded cards are deadwood (face cards 10, ace 1). When your deadwood is 10 or less after discarding, select the discard and press Knock; 0 deadwood is Gin (+25 bonus). If the opponent's deadwood is lower or equal when you knock, they undercut you (+25). First to 100 wins.") end } } } }
    G.set(string.format("You %d – CPU %d", scores[1], scores[2])); G.show()
end
