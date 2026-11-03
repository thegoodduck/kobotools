-- Hearts: The classic trick-taking card game against three computer players (to 100 points)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hearts = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("hearts")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local hands, trick, leader, turn, scores, round, broken, msg, G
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
        for p = 1, 4 do for _, c in ipairs(hands[p]) do if c.s == 4 and c.r == 2 then leader = p end end end
        turn = leader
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
    local advance
    local function play(p, i)
        local c = table.remove(hands[p], i)
        trick[#trick + 1] = { p = p, c = c }
        if c.s == 2 then broken = true end
        turn = p % 4 + 1
        if #trick == 4 then
            local suit = trick[1].c.s
            local win = trick[1]
            local sum = 0
            for _, t in ipairs(trick) do sum = sum + pts(t.c); if t.c.s == suit and val(t.c) > val(win.c) then win = t end end
            round[win.p] = round[win.p] + sum
            msg = NAMES[win.p] .. " takes the trick" .. (sum > 0 and (" (+" .. sum .. ")") or "")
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
        if turn ~= 1 and #trick < 4 then
            require("ui/uimanager"):scheduleIn(0.7, function() if turn ~= 1 and #trick < 4 then play(turn, cpuPick(turn)) end end)
        end
    end
    local function handGeo(w)
        local n = #hands[1]
        local cw = math.min(150, math.floor(w / 5))
        local step = n > 1 and math.min(cw + 4, math.floor((w - cw) / (n - 1))) or cw
        return cw, step
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw = 150
        local ch = math.floor(cw * 1.4)
        local pos = { { w / 2 - cw / 2, h / 2 + 10 }, { w / 2 - cw * 1.7, h / 2 - ch / 2 - 60 }, { w / 2 - cw / 2, h / 2 - ch - 120 }, { w / 2 + cw * 0.7, h / 2 - ch / 2 - 60 } }
        for _, t in ipairs(trick) do K.card(bb, x + pos[t.p][1], y + pos[t.p][2] - 80, cw, ch, t.c.r, t.c.s, true) end
        K.drawText(bb, "North " .. #hands[3], 26, x, y + 6, w, 36, K.WHITE, true)
        K.drawText(bb, "West " .. #hands[2], 26, x + 10, y + h / 2 - 200, 180, 36, K.WHITE, true)
        K.drawText(bb, "East " .. #hands[4], 26, x + w - 190, y + h / 2 - 200, 180, 36, K.WHITE, true)
        K.drawText(bb, msg or (turn == 1 and "Your turn — tap a raised card" or ""), 28, x, y + h - math.floor(math.min(150, w / 5) * 1.4) - 90, w, 40, K.C.lyellow, true)
        local hcw, step = handGeo(w)
        local hy = y + h - math.floor(hcw * 1.4) - 10
        for i, c in ipairs(hands[1]) do
            local up = turn == 1 and #trick < 4 and legal(1, c)
            K.card(bb, x + (i - 1) * step, hy - (up and 30 or 0), hcw, math.floor(hcw * 1.4), c.r, c.s, true)
        end
    end
    local function tap(tx, ty)
        if turn ~= 1 or #trick >= 4 then return end
        local hcw, step = handGeo(G.bw)
        local hy = G.bh - math.floor(hcw * 1.4) - 40
        if ty < hy then return end
        local i = math.min(#hands[1], math.floor(tx / step) + 1)
        local c = hands[1][i]
        if c and legal(1, c) then msg = nil; play(1, i) else msg = "You can't play that card now" ; G.redraw() end
    end
    scores = { 0, 0, 0, 0 }
    deal()
    G = K.game{ title = "Hearts", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New game", callback = function() scores = { 0, 0, 0, 0 }; deal(); msg = nil; advance() end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end },
          { text = "Rules", callback = function() K.viewer("Hearts", "Avoid points: each heart is 1, the queen of spades 13. The 2 of clubs leads the first trick. Follow suit if you can; otherwise play anything (no points on the first trick). Hearts can't be led until one has been played. Take all 26 points to 'shoot the moon' (everyone else gets 26). Lowest score when someone reaches 100 wins. (No passing in this version.)") end } } } }
    advance(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hearts", is_doc_only = false }
