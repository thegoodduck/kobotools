-- Sevens: Fan Tan: build each suit out from its 7, hold back the cards others need, be first out. You vs 3
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("sevens")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    local LIMIT = 50
    local NAMES = { "You", "West", "North", "East" }
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    -- lo[s], hi[s]: the run laid out in suit s (nil = its 7 isn't down yet)
    local hands, lo, hi, turn, phase, scores, roundNo, msg, last, G
    local closed = false
    local gen = 0 -- bumped at every deal, so a computer move scheduled for an older deal is dropped
    local SORT = { [1] = 1, [2] = 2, [4] = 3, [3] = 4 }
    local function sortHand(h) table.sort(h, function(a, b) if a.s ~= b.s then return SORT[a.s] < SORT[b.s] end return a.r < b.r end) end
    local function playable(c)
        if not lo[c.s] then return c.r == 7 end
        return c.r == lo[c.s] - 1 or c.r == hi[c.s] + 1
    end
    local function options(p) local o = {} for i, c in ipairs(hands[p]) do if playable(c) then o[#o + 1] = i end end return o end
    local function deal()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        gen = gen + 1
        hands = { {}, {}, {}, {} }
        for i, c in ipairs(d) do table.insert(hands[(i - 1) % 4 + 1], c) end
        sortHand(hands[1])
        lo, hi = {}, {}
        -- the 7♦ opens
        for p = 1, 4 do for _, c in ipairs(hands[p]) do if c.r == 7 and c.s == 3 then turn = p end end end
        phase, msg, last = "play", nil, nil
    end

    -- ---------------------------------------------------------------- computer players
    -- prefer cards that lead on to more of our own cards, and keep back the ones that only help others
    local function cpuPick(p)
        local opts = options(p)
        if #opts == 0 then return nil end
        local h = hands[p]
        local mine = {}
        for _, c in ipairs(h) do mine[c.s * 16 + c.r] = true end
        local best, bv
        for _, i in ipairs(opts) do
            local c = h[i]
            local v = 0
            local function chain(dir)
                local n, r = 0, c.r + dir
                while r >= 1 and r <= 13 and mine[c.s * 16 + r] do n = n + 1; r = r + dir end
                return n, r
            end
            if c.r == 7 then
                local up, down = chain(1), chain(-1)
                v = (up + down) * 2 - 3 -- opens two directions for everyone
            else
                local dir = c.r > 7 and 1 or -1
                local own, r = chain(dir)
                v = own * 2
                if r >= 1 and r <= 13 then v = v - 1.5 end -- frees the next card for someone else
                -- cards near the ends are dead weight later: get rid of them when they come up
                if c.r <= 2 or c.r >= 12 then v = v + 1.5 end
            end
            -- holding the last card of a suit you could block with: keep it if many cards are still to come
            v = v + math.random() * 0.5
            if not bv or v > bv then best, bv = i, v end
        end
        return best
    end

    -- ---------------------------------------------------------------- flow
    local advance
    local function status()
        G.set(string.format("Round %d · penalty points: you %d  W %d  N %d  E %d  (to %d)", roundNo, scores[1], scores[2], scores[3], scores[4], LIMIT))
    end
    local function endRound(winner)
        last = { winner = winner, lines = {} }
        for p = 1, 4 do
            local n = #hands[p]
            scores[p] = scores[p] + n
            last.lines[#last.lines + 1] = string.format("%s: %s", NAMES[p], n == 0 and "out!" or ("+" .. n .. " (" .. n .. " card" .. (n == 1 and "" or "s") .. " left)"))
        end
        local over = false
        for p = 1, 4 do if scores[p] >= LIMIT then over = true end end
        if over then
            local best = 1
            for p = 2, 4 do if scores[p] < scores[best] then best = p end end
            last.over = best
            stats.games = stats.games + 1
            if best == 1 then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
        phase = "done"
    end
    local function play(p, i)
        if i then
            local c = table.remove(hands[p], i)
            if not lo[c.s] then lo[c.s], hi[c.s] = 7, 7
            elseif c.r < lo[c.s] then lo[c.s] = c.r else hi[c.s] = c.r end
            msg = (p == 1 and "You play " or (NAMES[p] .. " plays ")) .. RN[c.r] .. SUITCH[c.s]
            if #hands[p] == 0 then endRound(p); status(); G.redraw(); return end
        else
            msg = (p == 1 and "You pass" or (NAMES[p] .. " passes"))
        end
        turn = p % 4 + 1
        advance()
    end
    advance = function()
        status(); G.redraw()
        if closed or phase ~= "play" or turn == 1 then return end
        local g = gen
        UIManager:scheduleIn(1, function()
            if closed or g ~= gen or phase ~= "play" or turn == 1 then return end
            play(turn, cpuPick(turn))
        end)
    end

    -- ---------------------------------------------------------------- drawing
    local function grid(w)
        local cw = math.floor((w - 20 - 12 * 4) / 13)
        local ch = math.floor(cw * 1.4)
        return cw, ch, 10, 150
    end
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
    local function passButton(w, htop) return { x = math.floor(w / 2) - 160, y = htop - 130, w = 320, h = 90 } end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        for i, p in ipairs({ 2, 3, 4 }) do
            local lx = x + 10 + (i - 1) * math.floor((w - 20) / 3)
            local lw = math.floor((w - 20) / 3) - 10
            local on = turn == p and phase == "play"
            K.rbox(bb, lx, y + 10, lw, 90, on and K.C.lyellow or K.rgb(0x1E, 0x5A, 0x3C), false, nil, 16)
            K.drawText(bb, NAMES[p], 28, lx, y + 12, lw, 42, on and K.BLACK or K.WHITE, true)
            K.drawText(bb, #hands[p] .. " cards", 24, lx, y + 54, lw, 40, on and K.BLACK or K.C.lyellow)
        end
        -- the layout: one row per suit, A .. K
        local cw, ch, gx, gy = grid(w)
        for s = 1, 4 do
            local ry = gy + (s - 1) * (ch + 12)
            for r = 1, 13 do
                local cx = gx + (r - 1) * (cw + 4)
                if lo[s] and r >= lo[s] and r <= hi[s] then
                    K.card(bb, x + cx, y + ry, cw, ch, r, s, true)
                else
                    local open = (not lo[s] and r == 7) or (lo[s] and (r == lo[s] - 1 or r == hi[s] + 1))
                    K.rbox(bb, x + cx, y + ry, cw, ch, false, open and K.C.lyellow or K.rgb(0x3E, 0x8A, 0x5E), open and 3 or 1, 8)
                    if r == 7 then K.drawText(bb, "7" .. SUITCH[s], 24, x + cx, y + ry + math.floor(ch / 2) - 20, cw, 40, K.rgb(0x7E, 0xBA, 0x8E), true) end
                end
            end
        end
        local hcw, hch, hpos, htop = handLayout(w, h)
        local myturn = phase == "play" and turn == 1
        local opts = myturn and options(1) or {}
        local text = msg or ""
        if myturn then text = #opts == 0 and "You can't play anything" or "Your turn — tap a raised card" end
        K.drawText(bb, text, 28, x, y + htop - 80 - (myturn and #opts == 0 and 100 or 0), w, 40, K.C.lyellow, true)
        if myturn and #opts == 0 then
            local b = passButton(w, htop)
            K.rbox(bb, x + b.x, y + b.y, b.w, b.h, K.C.lyellow, K.BLACK, 3, 20)
            K.drawText(bb, "Pass", 34, x + b.x, y + b.y, b.w, b.h, K.BLACK, true)
        end
        for i, c in ipairs(hands[1]) do
            local up = myturn and playable(c)
            K.card(bb, x + hpos[i].x, y + hpos[i].y - (up and 30 or 0), hcw, hch, c.r, c.s, true)
        end
        if phase == "done" and last then
            local bw, lh = w - 120, 46
            local bh = 140 + #last.lines * lh + 120
            local bx, by = x + 60, y + 160
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            local title = last.over and (last.over == 1 and "You win the game!" or (NAMES[last.over] .. " wins the game"))
                or (last.winner == 1 and "You're out first!" or (NAMES[last.winner] .. " is out first"))
            K.drawText(bb, title, 40, bx, by + 20, bw, 60, (last.over or last.winner) == 1 and K.C.green or K.C.red, true)
            for k, l in ipairs(last.lines) do K.drawText(bb, l, 28, bx, by + 100 + (k - 1) * lh, bw, lh, K.DARK) end
            K.drawText(bb, string.format("Totals: you %d, West %d, North %d, East %d", scores[1], scores[2], scores[3], scores[4]), 26,
                bx, by + bh - 110, bw, 40, K.BLACK, true)
            K.drawText(bb, last.over and "Lowest total wins · tap for a new game" or "Tap to deal the next round", 26, bx, by + bh - 60, bw, 44, K.C.blue, true)
        end
    end
    local newGame
    local function tap(tx, ty)
        if phase == "done" then
            if last and last.over then newGame() else roundNo = roundNo + 1; deal(); advance() end
            return
        end
        if phase ~= "play" or turn ~= 1 then return end
        local hcw, hch, hpos, htop = handLayout(G.bw, G.bh)
        if #options(1) == 0 then
            local b = passButton(G.bw, htop)
            if tx >= b.x and tx < b.x + b.w and ty >= b.y and ty < b.y + b.h then play(1, nil) end
            return
        end
        local hit
        for i = #hands[1], 1, -1 do
            local p = hpos[i]
            if tx >= p.x and tx < p.x + hcw and ty >= p.y - 30 and ty < p.y + hch then hit = i; break end
        end
        if not hit then return end
        if playable(hands[1][hit]) then play(1, hit)
        else
            local c = hands[1][hit]
            msg = lo[c.s] and ("Only the " .. (lo[c.s] > 1 and (RN[lo[c.s] - 1] .. SUITCH[c.s]) or "") .. ((lo[c.s] > 1 and hi[c.s] < 13) and " or the " or "")
                .. (hi[c.s] < 13 and (RN[hi[c.s] + 1] .. SUITCH[c.s]) or "") .. " fits there") or ("The 7" .. SUITCH[c.s] .. " has to come first")
            G.redraw()
            local g = gen
            UIManager:scheduleIn(2, function() if not closed and g == gen and turn == 1 then msg = nil; G.redraw() end end)
        end
    end
    newGame = function()
        scores, roundNo = { 0, 0, 0, 0 }, 1
        deal(); advance()
    end
    scores, roundNo = { 0, 0, 0, 0 }, 1
    deal()
    G = K.game{ keep = { app = "sevens",
            get = function()
                if closed or turn ~= 1 or phase ~= "play" then return false end
                return { hands = hands, lo = lo, hi = hi, scores = scores, roundNo = roundNo }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 4 or type(t.scores) ~= "table" then return false end
                -- a damaged saved game (bad cards, scores or runs) is dropped for a new one
                local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
                for p = 1, 4 do
                    if type(t.hands[p]) ~= "table" or not okn(t.scores[p], 0, math.huge) then return false end
                    for _, c in ipairs(t.hands[p]) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
                end
                if #t.hands[1] == 0 or (t.lo ~= nil and type(t.lo) ~= "table") or (t.hi ~= nil and type(t.hi) ~= "table") then return false end
                for s = 1, 4 do
                    local a, b = t.lo and t.lo[s], t.hi and t.hi[s]
                    if (a == nil) ~= (b == nil) or (a ~= nil and not (okn(a, 1, 7) and okn(b, 7, 13))) then return false end
                end
                hands, scores, roundNo = t.hands, t.scores, tonumber(t.roundNo) or 1
                lo, hi = {}, {}
                for s = 1, 4 do lo[s] = t.lo and tonumber(t.lo[s]) or nil; hi[s] = t.hi and tonumber(t.hi[s]) or nil end
                turn, phase, last = 1, "play", nil
                msg = "Game resumed — your turn"
            end },
        title = "Sevens", color = K.rgb(0x2F, 0x5D, 0x8A), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function() newGame() end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    advance(); G.show()
end
