-- TriPeaks: Solitaire: clear three peaks by playing cards one higher or lower
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("tripeaks")
    local stats = st:readSetting("stats", { played = 0, won = 0, best = 0 })
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs({ "played", "won", "best" }) do if type(stats[k]) ~= "number" then stats[k] = 0 end end
    local cards, stock, waste, streak, score, G
    local function deck()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        return K.shuffle(d)
    end
    local ROWS = { 3, 6, 9, 10 }
    local function covers(row, j)
        if row == 4 then return {} end
        if row == 3 then return { { 4, j }, { 4, j + 1 } } end
        if row == 2 then local p, k = math.floor((j - 1) / 2), (j - 1) % 2; return { { 3, 3 * p + k + 1 }, { 3, 3 * p + k + 2 } } end
        return { { 2, 2 * (j - 1) + 1 }, { 2, 2 * (j - 1) + 2 } }
    end
    local function free(row, j)
        for _, c in ipairs(covers(row, j)) do if cards[c[1]][c[2]] then return false end end
        return true
    end
    local function setup()
        local d = deck()
        cards = {}
        local k = 1
        for row = 1, 4 do cards[row] = {} for j = 1, ROWS[row] do cards[row][j] = d[k]; k = k + 1 end end
        stock = {} for i = k, 52 do stock[#stock + 1] = d[i] end
        waste = { table.remove(stock) }
        streak, score = 0, 0
        stats.played = stats.played + 1; st:saveSetting("stats", stats); st:flush()
    end
    local function left() local n = 0 for row = 1, 4 do for j = 1, ROWS[row] do if cards[row][j] then n = n + 1 end end end return n end
    local function status()
        if left() == 0 then G.set("All peaks cleared! Score " .. score) else G.set(string.format("Score %d   Streak %d   Stock %d   Cards left %d", score, streak, #stock, left())) end
    end
    local function pos(row, j, w, cw)
        local x
        if row == 4 then x = (j - 1) * cw
        elseif row == 3 then x = (j - 0.5) * cw
        elseif row == 2 then local p, k = math.floor((j - 1) / 2), (j - 1) % 2; x = (3 * p + k + 1) * cw
        else x = (3 * (j - 1) + 1.5) * cw end
        return math.floor(x + (w - 10 * cw) / 2)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw = math.floor(w / 10)
        local ch = math.floor(cw * 1.4)
        local dy = math.floor(ch * 0.55)
        for row = 1, 4 do for j = 1, ROWS[row] do
            local c = cards[row][j]
            if c then K.card(bb, x + pos(row, j, w, cw) + 2, y + 20 + (row - 1) * dy, cw - 4, ch, c.r, c.s, free(row, j)) end
        end end
        local by = y + h - math.floor(ch * 1.4) - 16 -- the stock and waste cards are drawn 1.4x: keep them on the board
        if #stock > 0 then K.card(bb, x + math.floor(w * 0.25), by, math.floor(cw * 1.4), math.floor(ch * 1.4), 1, 1, false) end
        K.drawText(bb, #stock .. " left", 26, x + math.floor(w * 0.25), by - 40, math.floor(cw * 1.4), 36, K.WHITE, true)
        local top = waste[#waste]
        if top then K.card(bb, x + math.floor(w * 0.55), by, math.floor(cw * 1.4), math.floor(ch * 1.4), top.r, top.s, true) end
    end
    local function tap(tx, ty)
        local cw = math.floor(G.bw / 10)
        local ch = math.floor(cw * 1.4)
        local dy = math.floor(ch * 0.55)
        local by = G.bh - math.floor(ch * 1.4) - 16
        if ty > by and tx > G.bw * 0.25 and tx < G.bw * 0.25 + cw * 1.4 then
            if #stock > 0 then waste[#waste + 1] = table.remove(stock); streak = 0 end
            status(); G.redraw(); return
        end
        for row = 4, 1, -1 do for j = 1, ROWS[row] do
            local c = cards[row][j]
            if c and free(row, j) then
                local cx, cy = pos(row, j, G.bw, cw), 20 + (row - 1) * dy
                if tx >= cx and tx < cx + cw and ty >= cy and ty < cy + ch then
                    local t = waste[#waste]
                    local diff = math.abs(c.r - t.r)
                    if diff == 1 or diff == 12 then
                        waste[#waste + 1] = c; cards[row][j] = nil
                        streak = streak + 1; score = score + streak * 10 + (row == 1 and 100 or 0)
                        if left() == 0 then
                            score = score + #stock * 50
                            stats.won = stats.won + 1; if score > stats.best then stats.best = score end
                            st:saveSetting("stats", stats); st:flush()
                        end
                    end
                    status(); G.redraw(left() == 0); return
                end
            end
        end end
    end
    setup()
    local U = K.undo(function() return { cards = cards, stock = stock, waste = waste, streak = streak, score = score } end, 300, function(t) cards, stock, waste, streak, score = t.cards, t.stock, t.waste, t.streak, t.score end)
    G = K.game{ keep = { app = "tripeaks",
        get = function() if left() == 0 then return nil end return { cards = cards, stock = stock, waste = waste, streak = streak, score = score } end,
        set = function(t) if type(t.cards) ~= "table" or #t.cards == 0 or type(t.stock) ~= "table" or type(t.waste) ~= "table" then return false end
            -- a damaged saved deal is dropped (a new one is dealt) rather than breaking every redraw
            local function okn(v, hi) return type(v) == "number" and v % 1 == 0 and v >= 1 and v <= hi end
            local function okc(c) return type(c) == "table" and okn(c.r, 13) and okn(c.s, 4) end
            for row = 1, #ROWS do
                if type(t.cards[row]) ~= "table" then return false end
                for j = 1, ROWS[row] do local c = t.cards[row][j]; if c and not okc(c) then return false end end
            end
            for _, p in ipairs({ t.stock, t.waste }) do for _, c in ipairs(p) do if not okc(c) then return false end end end
            cards, stock, waste, streak, score = t.cards, t.stock, t.waste, t.streak or 0, t.score or 0; stats.played = math.max(stats.won or 0, stats.played - 1); st:saveSetting("stats", stats); st:flush() end },
        title = "TriPeaks", color = K.C.felt, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New deal", callback = function() U.reset(); setup(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function()
            local wasWon = left() == 0
            if U.pop() then
                -- undoing a win takes it back off the score, so winning the deal again counts it once
                if wasWon and left() > 0 then stats.won = math.max(0, stats.won - 1); st:saveSetting("stats", stats); st:flush() end
                status(); G.redraw()
            else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Stats", callback = function() K.info(string.format("Played %d\nWon %d\nBest score %d", stats.played, stats.won, stats.best)) end },
          { text = "Rules", callback = function() K.viewer("TriPeaks", "Move uncovered cards onto the waste pile if they are one rank higher or lower (K and A wrap). Tap the stock to turn a new card. Runs score more. Clear all three peaks to win.") end } } } }
    status(); G.show()
end
