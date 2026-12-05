-- Big Two: the climbing card game from China. Beat the play on the table or pass; first to empty your hand wins
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("bigtwo")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local score = st:readSetting("score", { 0, 0, 0, 0 })
    local NAMES = { "You", "West", "North", "East" }
    local hands, turn, tbl, tblCards, owner, first, picked, said, over, G
    local busy = false

    local function newRound()
        hands = R.deal()
        for p = 1, 4 do if R.has(hands[p], 1, 1) then turn = p end end
        tbl, tblCards, owner, first = nil, nil, nil, true
        picked, said, over = {}, { "", "", "", "" }, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function pickedCards()
        local cs = {}
        for _, c in ipairs(hands[1]) do if picked[c] then cs[#cs + 1] = c end end
        return cs
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        if turn ~= 1 then return G.set(NAMES[turn] .. " is thinking…") end
        local cs = pickedCards()
        local cls = #cs > 0 and R.classify(cs)
        local s = tbl and ("Beat the " .. R.describe(tblCards) .. " or pass") or (first and "You start: your play must include the 3♦" or "Your lead: play anything")
        if #cs > 0 then
            if not cls then s = "Picked: not a valid play"
            elseif tbl and not R.beats(cls, tbl) then s = "Picked: " .. R.describe(cs) .. ", which doesn't beat it"
            else s = "Picked: " .. R.describe(cs) .. " · tap Play" end
        end
        G.set(s)
    end
    -- finish a round: the others lose a point per card left (double from 10, triple with all 13)
    local function finish(winner)
        local pen = {}
        for p = 1, 4 do
            local n = #hands[p]
            pen[p] = n >= 13 and n * 3 or (n >= 10 and n * 2 or n)
            score[p] = score[p] - pen[p]
        end
        if winner == 1 then stats.wins = stats.wins + 1 end
        st:saveSetting("stats", stats); st:saveSetting("score", score); st:flush()
        over = (winner == 1 and "You win the round! ★" or (NAMES[winner] .. " goes out first")) ..
            string.format(" · score: you %d, W %d, N %d, E %d", score[1], score[2], score[3], score[4])
    end
    local step
    local function play(p, cs)
        local cls = R.classify(cs)
        for _, c in ipairs(cs) do
            for k, h in ipairs(hands[p]) do if h == c then table.remove(hands[p], k) break end end
        end
        tbl, tblCards, owner, first = cls, R.sort({ unpack(cs) }), p, false
        said[p] = R.describe(cs)
        if #hands[p] == 0 then finish(p) return end
        turn = p % 4 + 1
        if turn == owner then tbl, tblCards = nil, nil end
    end
    local function pass(p)
        said[p] = "pass"
        turn = p % 4 + 1
        -- everyone else passed: the last player to play leads afresh
        if turn == owner then tbl, tblCards = nil, nil; for q = 1, 4 do if q ~= owner then said[q] = "" end end end
    end
    -- the computer players move one at a time, a second apart
    step = function()
        busy = false
        if over or turn == 1 then status(); return G.redraw() end
        local danger = #hands[1] == 1 or #hands[(turn % 4) + 1] == 1
        local cs = R.choose(hands[turn], tbl, first, danger)
        if cs then play(turn, cs) else pass(turn) end
        status(); G.redraw(over and true)
        if not over and turn ~= 1 then busy = true; UIManager:scheduleIn(1.2, step) end
    end
    local function kick()
        if not over and turn ~= 1 and not busy then busy = true; UIManager:scheduleIn(1, step) end
    end

    -- layout
    local function geom(w, h)
        local cw = math.min(150, math.floor((w - 40) / 6.5))
        local ch = math.floor(cw * 1.4)
        local handY = h - ch - 20
        return cw, ch, handY
    end
    local function handStep(w, cw)
        local n = #hands[1]
        if n <= 1 then return 0 end
        return math.min(cw + 6, math.floor((w - 30 - cw) / (n - 1)))
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x1E, 0x5A, 0x3A))
        local cw, ch, handY = geom(w, h)
        -- the three computer players: name, cards left, what they last did
        local spots = { nil, { x + 20, y + 330 }, { x + math.floor(w / 2) - 130, y + 20 }, { x + w - 280, y + 330 } }
        for p = 2, 4 do
            local sx, sy = spots[p][1], spots[p][2]
            local active = turn == p and not over
            K.rbox(bb, sx, sy, 260, 150, active and K.C.lyellow or K.rgb(0xE8, 0xF0, 0xE8), active and K.C.orange or K.BLACK, active and 5 or 2, 16)
            K.drawText(bb, NAMES[p], 30, sx, sy + 10, 260, 40, K.BLACK, true)
            K.drawText(bb, #hands[p] .. (#hands[p] == 1 and " card" or " cards"), 26, sx, sy + 52, 260, 36, #hands[p] <= 2 and K.C.red or K.DARK, #hands[p] <= 2)
            K.drawText(bb, said[p] ~= "" and said[p] or " ", 22, sx + 6, sy + 98, 248, 36, said[p] == "pass" and K.GRAY or K.C.blue)
        end
        -- the table
        local cx, cy = x + math.floor(w / 2), y + 420
        if tblCards then
            local n = #tblCards
            local tw = cw + (n - 1) * math.floor(cw * 0.55)
            local tx = cx - math.floor(tw / 2)
            for i, c in ipairs(tblCards) do K.card(bb, tx + (i - 1) * math.floor(cw * 0.55), cy - math.floor(ch / 2), cw, ch, R.KRANK[c.v], R.KSUIT[c.s], true) end
            K.drawText(bb, NAMES[owner] .. ": " .. R.describe(tblCards), 24, x, cy + math.floor(ch / 2) + 8, w, 36, K.C.lyellow)
        else
            K.drawText(bb, over and " " or ((turn == 1 and "Your lead" or (NAMES[turn] .. " leads"))), 30, x, cy - 20, w, 40, K.rgb(0xA8, 0xD0, 0xB8), true)
        end
        -- your hand: picked cards sit higher
        if said[1] ~= "" then K.drawText(bb, "You: " .. said[1], 22, x, handY - 90, w, 30, K.rgb(0xC8, 0xE8, 0xD0)) end
        local step = handStep(w, cw)
        local n = #hands[1]
        local hx = x + math.floor((w - (cw + (n - 1) * step)) / 2)
        for i, c in ipairs(hands[1]) do
            local up = picked[c] and 44 or 0
            K.card(bb, hx + (i - 1) * step, y + handY - up, cw, ch, R.KRANK[c.v], R.KSUIT[c.s], true, picked[c])
        end
        if over then
            local bx, bw, bh = x + 60, w - 120, 230
            local by = y + 500
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            local win = over:find("You win")
            K.drawText(bb, win and "You win! ★" or (over:match("^(.-) ·") or over), 36, bx, by + 24, bw, 56, win and K.C.green or K.C.red, true)
            K.drawText(bb, string.format("Score: you %d · West %d · North %d · East %d", score[1], score[2], score[3], score[4]), 24, bx, by + 100, bw, 36, K.DARK)
            K.drawText(bb, "New for the next round", 24, bx, by + 160, bw, 36, K.C.blue)
        end
    end
    local function tap(tx, ty)
        if over or not hands then return end
        local cw, ch, handY = geom(G.bw, G.bh)
        if ty < handY - 50 then return end
        local step = handStep(G.bw, cw)
        local n = #hands[1]
        local hx = math.floor((G.bw - (cw + (n - 1) * step)) / 2)
        -- the last card overlapping wins: search from the right
        for i = n, 1, -1 do
            local cx = hx + (i - 1) * step
            local c = hands[1][i]
            local top = handY - (picked[c] and 44 or 0)
            if tx >= cx and tx < cx + cw and ty >= top and ty < top + ch then
                picked[c] = not picked[c] or nil
                status(); return G.redraw()
            end
        end
    end
    newRound()
    G = K.game{ title = "Big Two", color = K.rgb(0x1E, 0x5A, 0x3A), paint = paint, tap = tap, on_close = function() UIManager:unschedule(step); on_close() end, rows = {
        { { text = "Play", callback = function()
              if over or turn ~= 1 then return end
              local cs = pickedCards()
              local cls = #cs > 0 and R.classify(cs)
              if not cls then return status("Pick a single, pair, three of a kind or a five-card hand") end
              if first and not R.has(cs, 1, 1) then return status("The first play must include the 3♦") end
              if tbl and not R.beats(cls, tbl) then return status("That doesn't beat the " .. R.describe(tblCards)) end
              picked = {}
              play(1, cs)
              status(); G.redraw(over and true)
              kick()
          end },
          { text = "Pass", callback = function()
              if over or turn ~= 1 then return end
              if not tbl then return status("You lead: you can't pass") end
              picked = {}
              pass(1); status(); G.redraw(); kick()
          end },
          { text = "Hint", callback = function()
              if over or turn ~= 1 then return end
              local cs = R.choose(hands[1], tbl, first, false)
              picked = {}
              if not cs then return status("Hint: pass, and keep your strong cards for later") end
              for _, c in ipairs(cs) do picked[c] = true end
              status(); G.redraw()
          end },
          { text = "New", callback = function()
              UIManager:unschedule(step); busy = false
              newRound(); status(); G.redraw(true); kick()
          end } } } }
    status(); G.show(); kick()
end
