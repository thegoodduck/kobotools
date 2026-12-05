-- Cassino: the classic fishing card game. Take table cards that add up to your card, build, or trail; first to 21
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("cassino")
    local stats = st:readSetting("stats", { matches = 0, won = 0 })
    local s, turn, dealer, totals, msg, handOver, matchOver, lastScore, G
    local busy = false
    dealer = 1

    local function newHand()
        dealer = 3 - dealer
        s = R.newHand()
        turn = 3 - dealer
        msg, handOver = (turn == 1 and "You play first" or "The computer plays first"), false
    end
    local function newMatch()
        totals, matchOver, lastScore = { 0, 0 }, false, nil
        stats.matches = stats.matches + 1
        st:saveSetting("stats", stats); st:flush()
        dealer = 1
        newHand()
    end
    local function status(m)
        if m then return G.set(m) end
        if matchOver then return G.set(matchOver) end
        local left = #s.deck / 8
        G.set(string.format("Match: you %d · computer %d (to 21) · %d deal%s left%s", totals[1], totals[2], left, left == 1 and "" or "s",
            (not handOver and turn == 1) and " · your turn" or ""))
    end
    local function describe(a, c)
        if a.kind == "take" then
            local names = {}
            for _, i in ipairs(a.idx) do names[#names + 1] = R.itemName(s.table[i]) end
            return "Take " .. table.concat(names, " + ") .. " with the " .. R.name(c)
        elseif a.kind == "build" then
            return "Build " .. a.to .. ": put the " .. R.name(c) .. " on the " .. R.itemName(s.table[a.idx])
        end
        return "Lay the " .. R.name(c) .. " on the table"
    end
    local step
    local function afterPlay()
        if #s.hands[1] == 0 and #s.hands[2] == 0 then
            if #s.deck == 0 then
                R.finish(s)
                local sc = R.score(s)
                lastScore = sc
                totals[1], totals[2] = totals[1] + sc[1].total, totals[2] + sc[2].total
                handOver = true
                if (totals[1] >= 21 or totals[2] >= 21) and totals[1] ~= totals[2] then
                    local you = totals[1] > totals[2]
                    if you then stats.won = stats.won + 1 end
                    st:saveSetting("stats", stats); st:flush()
                    matchOver = (you and "You win the match! ★ " or "The computer wins the match · ") .. totals[1] .. "–" .. totals[2]
                end
                return
            end
            R.dealRound(s)
        end
        turn = 3 - turn
    end
    local function schedule(t) busy = true; UIManager:scheduleIn(t, step) end
    step = function()
        busy = false
        if handOver or turn ~= 2 then status(); return G.redraw() end
        local c, a = R.choose(s, 2)
        msg = "Computer: " .. describe(a, c):gsub("^%u", string.lower)
        local res = R.apply(s, 2, c, a)
        if res.sweep then msg = msg .. " · a sweep!" end
        afterPlay()
        status(); G.redraw(handOver)
        if not handOver and turn == 2 then schedule(1.2) end
    end
    local function kick() if not busy and not handOver and turn == 2 then schedule(1.2) end end

    -- layout
    local function geom(w, h)
        local tw = math.floor((w - 60) / 5)   -- table cards
        local th = math.floor(tw * 1.4)
        local hw = math.min(190, math.floor((w - 50) / 4))  -- your hand
        local hh = math.floor(hw * 1.4)
        return tw, th, hw, hh, h - hh - 16
    end
    local function itemPos(i, w, h)
        local tw, th = geom(w, h)
        local row, col = math.floor((i - 1) / 5), (i - 1) % 5
        return 10 + col * (tw + 10), 150 + row * (th + 46)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x5A, 0x4A))
        local tw, th, hw, hh, handY = geom(w, h)
        -- the computer, top
        local cards = #s.hands[2]
        for i = 1, cards do K.card(bb, x + 20 + (i - 1) * 40, y + 12, 80, 112, 1, 1, false) end
        K.drawTextL(bb, string.format("Computer · taken %d · sweeps %d", #s.piles[2], s.sweeps[2]), 24, x + 20 + 4 * 40 + 70, y + 30, K.rgb(0xE0, 0xF0, 0xE8), true)
        K.drawTextL(bb, string.format("Deck %d", #s.deck), 22, x + 20 + 4 * 40 + 70, y + 74, K.rgb(0xB8, 0xD8, 0xC8))
        -- the table
        if #s.table == 0 then K.drawText(bb, "The table is empty", 26, x, y + 300, w, 40, K.rgb(0xA8, 0xD0, 0xC0)) end
        for i, it in ipairs(s.table) do
            local px, py = itemPos(i, w, h)
            local n = #it.cards
            local off = math.min(14, n > 1 and math.floor(40 / (n - 1)) or 0)
            for k, c in ipairs(it.cards) do K.card(bb, x + px + (k - 1) * off, y + py + (k - 1) * off - (n - 1) * off, tw - (n - 1) * off, th, c.r, c.s, true) end
            if it.build then
                K.rbox(bb, x + px - 4, y + py - 4 - (n - 1) * off, tw + 8, th + 8 + (n - 1) * off, false, it.owner == 1 and K.C.blue or K.C.red, 5, 10)
                K.drawText(bb, "Build " .. it.val .. (it.owner == 1 and " · yours" or " · theirs"), 20, x + px, y + py + th + 4, tw, 30, K.C.lyellow, true)
            end
        end
        if msg then K.drawText(bb, msg, 24, x + 10, y + handY - 118, w - 20, 34, K.C.lyellow) end
        K.drawText(bb, string.format("You · taken %d · sweeps %d", #s.piles[1], s.sweeps[1]), 22, x, y + handY - 76, w, 32, K.rgb(0xE0, 0xF0, 0xE8))
        -- your hand
        local n = #s.hands[1]
        local hx = x + math.floor((w - (n * hw + (n - 1) * 12)) / 2)
        for i, c in ipairs(s.hands[1]) do K.card(bb, hx + (i - 1) * (hw + 12), y + handY, hw, hh, c.r, c.s, true) end
        if handOver and lastScore then
            local bx, bw, bh = x + 40, w - 80, 470
            local by = y + 230
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, matchOver and (totals[1] > totals[2] and "You win the match! ★" or "The computer wins") or "End of the deck", 34, bx, by + 16, bw, 50, matchOver and (totals[1] > totals[2] and K.C.green or K.C.red) or K.BLACK, true)
            local a, b = lastScore[1], lastScore[2]
            local rows = {
                { "", "You", "Computer" },
                { "Cards (" .. a.ncards .. "–" .. b.ncards .. ")", a.cards, b.cards },
                { "Spades (" .. a.nspades .. "–" .. b.nspades .. ")", a.spades, b.spades },
                { "Big Cassino 10♦", a.big, b.big },
                { "Little Cassino 2♠", a.little, b.little },
                { "Aces", a.aces, b.aces },
                { "Sweeps", a.sweeps, b.sweeps },
                { "This deal", a.total, b.total },
                { "Match", totals[1], totals[2] },
            }
            for k, r in ipairs(rows) do
                local ry = by + 72 + (k - 1) * 40
                local bold = k == 1 or k >= 8
                K.drawTextL(bb, r[1], 22, bx + 30, ry, K.DARK, bold)
                K.drawText(bb, tostring(r[2]), 22, bx + bw - 330, ry - 6, 140, 34, K.BLACK, bold)
                K.drawText(bb, tostring(r[3]), 22, bx + bw - 180, ry - 6, 160, 34, K.BLACK, bold)
            end
        end
    end
    local function tap(tx, ty)
        if handOver or turn ~= 1 or busy then return end
        local tw, th, hw, hh, handY = geom(G.bw, G.bh)
        if ty < handY then return end
        local n = #s.hands[1]
        local hx = math.floor((G.bw - (n * hw + (n - 1) * 12)) / 2)
        local i = math.floor((tx - hx) / (hw + 12)) + 1
        local c = s.hands[1][i]
        if not c or tx > hx + (i - 1) * (hw + 12) + hw then return end
        local acts = R.actions(s, 1, c)
        if #acts == 0 then return status("Keep the " .. R.name(c) .. ": it's the card that takes your build") end
        local names = {}
        for k, a in ipairs(acts) do names[k] = describe(a, c) end
        K.choose("Play the " .. R.name(c), names, function(k)
            local a = acts[k]
            msg = "You: " .. names[k]:gsub("^%u", string.lower)
            local res = R.apply(s, 1, c, a)
            if res.sweep then msg = msg .. " · a sweep! ★" end
            afterPlay()
            status(); G.redraw(handOver)
            kick()
        end)
    end
    newMatch()
    G = K.game{ title = "Cassino", color = K.rgb(0x2A, 0x5A, 0x4A), paint = paint, tap = tap, on_close = function() UIManager:unschedule(step); on_close() end, rows = {
        { { text = "Next deck", callback = function()
              if not handOver or matchOver then return end
              newHand(); status(); G.redraw(true); kick()
          end },
          { text = "New match", callback = function()
              UIManager:unschedule(step); busy = false
              newMatch(); status(); G.redraw(true); kick()
          end },
          { text = "Stats", callback = function() K.info(string.format("Matches %d · won %d", stats.matches, stats.won)) end } } } }
    status(); G.show(); kick()
end
