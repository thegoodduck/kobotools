-- Hearts: The classic trick-taking card game against three computer players (to 100 points)
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("hearts")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- a damaged tally keeps what is readable
    if type(stats) ~= "table" then stats = {} end
    if type(stats.games) ~= "number" then stats.games = 0 end
    if type(stats.wins) ~= "number" then stats.wins = 0 end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okCard(c) return type(c) == "table" and okn(c.r, 1, 13) and okn(c.s, 1, 4) end
    -- a damaged saved game is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t.hands) ~= "table" or type(t.scores) ~= "table" or type(t.round) ~= "table" then return false end
        if not okn(t.leader, 1, 4) and not (t.leader == nil and t.phase == "pass") then return false end
        for p = 1, 4 do
            if type(t.hands[p]) ~= "table" or #t.hands[p] > 13 or type(t.scores[p]) ~= "number" or type(t.round[p]) ~= "number" then return false end
            for _, c in ipairs(t.hands[p]) do if not okCard(c) then return false end end
        end
        if t.trick ~= nil then
            if type(t.trick) ~= "table" or #t.trick >= 4 then return false end
            for _, e in ipairs(t.trick) do if type(e) ~= "table" or not okn(e.p, 1, 4) or not okCard(e.c) then return false end end
        end
        return true
    end
    local hands, trick, leader, turn, scores, round, broken, msg, G
    -- passing: before each hand three cards go left, right, across, then a hand with no passing
    local phase, handno, sel = "play", 0, {}
    local PASS = { { to = 1, name = "West" }, { to = 3, name = "East" }, { to = 2, name = "North" } }
    local NAMES = { "You", "West", "North", "East" }
    local function val(c) return c.r == 1 and 14 or c.r end
    local function pts(c) return (c.s == 2 and 1 or 0) + ((c.s == 1 and c.r == 12) and 13 or 0) end
    local function deal()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        hands = { {}, {}, {}, {} }
        for i, c in ipairs(d) do table.insert(hands[(i - 1) % 4 + 1], c) end
        table.sort(hands[1], function(a, b) if a.s ~= b.s then return a.s < b.s end return val(a) < val(b) end)
        round = { 0, 0, 0, 0 }
        trick, broken = {}, false
        handno = handno + 1
        sel = {}
        if PASS[(handno - 1) % 4 + 1] then
            phase, turn = "pass", 1
        else
            phase = "play"
            for p = 1, 4 do for _, c in ipairs(hands[p]) do if c.s == 4 and c.r == 2 then leader = p end end end
            turn = leader
        end
    end
    local function sortMine()
        table.sort(hands[1], function(a, b) if a.s ~= b.s then return a.s < b.s end return val(a) < val(b) end)
    end
    -- the computer passes its most dangerous cards: the queen, ace and king of spades, then high hearts, then high cards
    local function cpuPass(p)
        local h = hands[p]
        local idx = {}
        for i = 1, #h do idx[i] = i end
        local function danger(c)
            if c.s == 1 and c.r == 12 then return 100 end
            if c.s == 1 and val(c) > 12 then return 90 + val(c) end
            if c.s == 2 then return 30 + val(c) end
            return val(c)
        end
        table.sort(idx, function(a, b) return danger(h[a]) > danger(h[b]) end)
        return { idx[1], idx[2], idx[3] }
    end
    local advance
    local function doPass()
        local dir = PASS[(handno - 1) % 4 + 1]
        local out = {}
        for p = 1, 4 do
            local pick = p == 1 and {} or cpuPass(p)
            if p == 1 then for i in pairs(sel) do pick[#pick + 1] = i end end
            table.sort(pick, function(a, b) return a > b end)
            out[p] = {}
            for _, i in ipairs(pick) do out[p][#out[p] + 1] = table.remove(hands[p], i) end
        end
        for _, c in ipairs(hands[1]) do c.got = nil end
        local got = {}
        for p = 1, 4 do
            local to = (p + dir.to - 1) % 4 + 1
            for _, c in ipairs(out[p]) do
                if to == 1 then c.got = true; got[#got + 1] = ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[c.r] .. K.SUITS[c.s] end
                table.insert(hands[to], c)
            end
        end
        sortMine()
        sel = {}
        phase = "play"
        for p = 1, 4 do for _, c in ipairs(hands[p]) do if c.s == 4 and c.r == 2 then leader = p end end end
        turn = leader
        msg = "You got " .. table.concat(got, " ") .. " (marked)"
        advance()
    end
    local function legal(p, c)
        local h = hands[p]
        if #trick == 0 then
            if #h == 13 then return c.s == 4 and c.r == 2 end
            if c.s == 2 and not broken then for _, x in ipairs(h) do if x.s ~= 2 then return false end end end
            return true
        end
        local suit = trick[1].c.s
        if c.s == suit then return true end
        for _, x in ipairs(h) do if x.s == suit then return false end end
        if #h == 13 and pts(c) > 0 then for _, x in ipairs(h) do if pts(x) == 0 then return false end end end
        return true
    end
    local function cpuPick(p)
        local h = hands[p]
        local opts = {}
        for i, c in ipairs(h) do if legal(p, c) then opts[#opts + 1] = i end end
        if #trick == 0 then
            table.sort(opts, function(a, b) return val(h[a]) < val(h[b]) end)
            return opts[1]
        end
        local suit = trick[1].c.s
        local high = 0
        for _, t in ipairs(trick) do if t.c.s == suit and val(t.c) > high then high = val(t.c) end end
        if h[opts[1]].s == suit then
            local best, bv
            for _, i in ipairs(opts) do local v = val(h[i]); if v < high and (not bv or v > bv) then best, bv = i, v end end
            if best then return best end
            if #trick == 3 then local hi = opts[1] for _, i in ipairs(opts) do if val(h[i]) > val(h[hi]) then hi = i end end return hi end
            local lo = opts[1] for _, i in ipairs(opts) do if val(h[i]) < val(h[lo]) then lo = i end end return lo
        end
        for _, i in ipairs(opts) do if h[i].s == 1 and h[i].r == 12 then return i end end
        local worst = opts[1]
        for _, i in ipairs(opts) do if pts(h[i]) > pts(h[worst]) or (pts(h[i]) == pts(h[worst]) and val(h[i]) > val(h[worst])) then worst = i end end
        return worst
    end
    local function play(p, i)
        local c = table.remove(hands[p], i)
        if p == 1 then for _, x in ipairs(hands[1]) do x.got = nil end end
        trick[#trick + 1] = { p = p, c = c }
        if c.s == 2 then broken = true end
        turn = p % 4 + 1
        if #trick == 4 then
            local suit = trick[1].c.s
            local win = trick[1]
            local sum = 0
            for _, t in ipairs(trick) do sum = sum + pts(t.c); if t.c.s == suit and val(t.c) > val(win.c) then win = t end end
            round[win.p] = round[win.p] + sum
            msg = (win.p == 1 and "You take" or (NAMES[win.p] .. " takes")) .. " the trick" .. (sum > 0 and (" (+" .. sum .. ")") or "")
            G.redraw()
            require("ui/uimanager"):scheduleIn(1.5, function()
                trick = {}
                leader, turn = win.p, win.p
                if #hands[1] == 0 then
                    local moon
                    for q = 1, 4 do if round[q] == 26 then moon = q end end
                    for q = 1, 4 do scores[q] = scores[q] + (moon and (q == moon and 0 or 26) or round[q]) end
                    msg = moon and (NAMES[moon] .. " shot the moon!") or ("Round over: " .. table.concat(round, " / "))
                    local over = false
                    for q = 1, 4 do if scores[q] >= 100 then over = true end end
                    if over then
                        local best = 1 for q = 2, 4 do if scores[q] < scores[best] then best = q end end
                        stats.games = stats.games + 1; if best == 1 then stats.wins = stats.wins + 1 end
                        st:saveSetting("stats", stats); st:flush()
                        K.info("Game over — " .. NAMES[best] .. " wins!\n" .. string.format("Scores: %d / %d / %d / %d", scores[1], scores[2], scores[3], scores[4]), 8)
                        scores = { 0, 0, 0, 0 }
                    end
                    deal()
                end
                advance()
            end)
            return
        end
        advance()
    end
    advance = function()
        G.set(string.format("You %d · W %d · N %d · E %d   (this hand %d)", scores[1], scores[2], scores[3], scores[4], round[1]))
        G.redraw()
        if phase == "play" and turn ~= 1 and #trick < 4 then
            require("ui/uimanager"):scheduleIn(0.7, function() if turn ~= 1 and #trick < 4 then play(turn, cpuPick(turn)) end end)
        end
    end
    local passButton
    -- hand layout: one row up to 7 cards, else two overlapping rows (back row shows its corners),
    -- so every rank and suit stays readable. Returns card width/height, per-card x, y (top), top.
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
        return cw, ch, pos, top
    end
    function passButton(w, htop) return math.floor(w / 2) - 200, htop - 200, 400, 90 end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw = 150
        local ch = math.floor(cw * 1.4)
        local pos = { { w / 2 - cw / 2, h / 2 + 10 }, { w / 2 - cw * 1.7, h / 2 - ch / 2 - 60 }, { w / 2 - cw / 2, h / 2 - ch - 120 }, { w / 2 + cw * 0.7, h / 2 - ch / 2 - 60 } }
        local hcw, hch, hpos, htop = handLayout(w, h)
        for _, t in ipairs(trick) do
            local ty = pos[t.p][2] - 80
            -- your trick card stays clear of the (possibly two-row) hand and its message line
            if t.p == 1 then ty = math.min(ty, htop - 130 - ch) end
            K.card(bb, x + pos[t.p][1], y + ty, cw, ch, t.c.r, t.c.s, true)
        end
        K.drawText(bb, "North " .. #hands[3], 26, x, y + 6, w, 36, K.WHITE, true)
        K.drawText(bb, "West " .. #hands[2], 26, x + 10, y + h / 2 - 200, 180, 36, K.WHITE, true)
        K.drawText(bb, "East " .. #hands[4], 26, x + w - 190, y + h / 2 - 200, 180, 36, K.WHITE, true)
        if phase == "pass" then
            local dir = PASS[(handno - 1) % 4 + 1]
            local n = 0 for _ in pairs(sel) do n = n + 1 end
            K.drawText(bb, string.format("Choose 3 cards to pass to %s  (%d of 3)", dir.name, n), 28, x, y + htop - 85, w, 40, K.C.lyellow, true)
            local bx, by, bw, bh = passButton(w, htop)
            K.rbox(bb, x + bx, y + by, bw, bh, n == 3 and K.C.lyellow or K.GRAY_E, K.BLACK, 3, 20)
            K.drawText(bb, "Pass to " .. dir.name .. "  →", 32, x + bx, y + by, bw, bh, n == 3 and K.BLACK or K.GRAY, true)
        else
            K.drawText(bb, msg or (turn == 1 and "Your turn — tap a raised card" or ""), 28, x, y + htop - 85, w, 40, K.C.lyellow, true)
        end
        for i, c in ipairs(hands[1]) do
            local up = phase == "play" and turn == 1 and #trick < 4 and legal(1, c)
            if phase == "pass" then up = sel[i] end
            K.card(bb, x + hpos[i].x, y + hpos[i].y - (up and 30 or 0), hcw, hch, c.r, c.s, true, (phase == "pass" and sel[i]) or (phase == "play" and c.got) or nil)
        end
    end
    local function tap(tx, ty)
        if turn ~= 1 or #trick >= 4 then return end
        local hcw, hch, hpos, htop = handLayout(G.bw, G.bh)
        if phase == "pass" then
            local n = 0 for _ in pairs(sel) do n = n + 1 end
            local bx, by, bw, bh = passButton(G.bw, htop)
            if tx >= bx and tx < bx + bw and ty >= by and ty < by + bh then
                if n == 3 then doPass() end
                return
            end
        end
        -- topmost card under the finger (later cards are drawn over earlier ones)
        local hit
        for i = #hands[1], 1, -1 do
            local p = hpos[i]
            if tx >= p.x and tx < p.x + hcw and ty >= p.y - 30 and ty < p.y + hch then hit = i; break end
        end
        if not hit then return end
        if phase == "pass" then
            local n = 0 for _ in pairs(sel) do n = n + 1 end
            if sel[hit] then sel[hit] = nil elseif n < 3 then sel[hit] = true end
            G.redraw()
            return
        end
        local c = hands[1][hit]
        if legal(1, c) then msg = nil; play(1, hit) else msg = "You can't play that card now"; G.redraw() end
    end
    scores = { 0, 0, 0, 0 }
    deal()
    G = K.game{ keep = { app = "hearts",
        get = function() if turn ~= 1 or #trick >= 4 then return false end return { hands = hands, trick = trick, leader = leader, scores = scores, round = round, broken = broken, phase = phase, handno = handno } end,
        set = function(t) if not okSaved(t) then return false end hands, trick, leader, turn, scores, round, broken, msg = t.hands, t.trick or {}, t.leader, 1, t.scores, t.round, t.broken == true, "Game resumed — your turn"; phase = t.phase == "pass" and "pass" or "play"; handno = okn(t.handno, 1, math.huge) and t.handno or 4; sel = {} end },
        title = "Hearts", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New game", callback = function() if turn ~= 1 and phase == "play" then return end scores = { 0, 0, 0, 0 }; handno = 0; deal(); msg = nil; advance() end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end },
          { text = "Rules", callback = function() K.viewer("Hearts", "Avoid points: each heart is 1, the queen of spades 13. The 2 of clubs leads the first trick. Follow suit if you can; otherwise play anything (no points on the first trick). Hearts can't be led until one has been played. Take all 26 points to 'shoot the moon' (everyone else gets 26). Lowest score when someone reaches 100 wins. Before each hand you pass three cards: to the left (West), then the right (East), then across (North); every fourth hand nobody passes. The cards you receive are marked until you play.") end } } } }
    advance(); G.show()
end
