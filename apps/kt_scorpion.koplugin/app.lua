-- Scorpion: Solitaire: build each suit from King down to Ace, moving any face-up card with what's on it
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("scorpion")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    -- the tally survives a damaged file: unreadable counts restart at 0
    local stats = st:readSetting("stats")
    if type(stats) ~= "table" then stats = {} end
    stats.played = okn(stats.played, 0, 1e9) and stats.played or 0
    stats.won = okn(stats.won, 0, 1e9) and stats.won or 0
    local cols, reserve, sel, counted, G
    local function setup()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        cols = {}
        local k = 1
        for i = 1, 7 do cols[i] = {} for j = 1, 7 do local c = d[k]; k = k + 1; c.up = not (i <= 4 and j <= 3); cols[i][j] = c end end
        reserve = { d[50], d[51], d[52] }
        for _, c in ipairs(reserve) do c.up = true end
        sel, counted = nil, false
        stats.played = stats.played + 1; st:saveSetting("stats", stats); st:flush()
    end
    local function won()
        local runs = 0
        for i = 1, 7 do
            local c = cols[i]
            if #c == 13 then local ok = true for j = 1, 13 do if not c[j].up or c[j].s ~= c[1].s or c[j].r ~= 14 - j then ok = false end end if ok then runs = runs + 1 end end
        end
        return runs == 4
    end
    local function flip() for i = 1, 7 do local t = cols[i][#cols[i]]; if t then t.up = true end end end
    local function geo(w) local cw = math.floor(w / 7) - 8; return cw, math.floor(cw * 1.4), math.floor(cw * 0.25), math.floor(cw * 0.45) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw, ch, down, up = geo(w)
        for i = 1, 7 do
            local cx, cy = x + (i - 1) * (cw + 8) + 4, y + 10
            if #cols[i] == 0 then K.rbox(bb, cx, cy, cw, ch, false, K.WHITE, 2, 10) end
            for j, c in ipairs(cols[i]) do
                K.card(bb, cx, cy, cw, ch, c.r, c.s, c.up, sel and sel[1] == i and j >= sel[2])
                cy = cy + (c.up and up or down)
            end
        end
        if #reserve > 0 then
            K.card(bb, x + w - cw - 20, y + h - ch - 10, cw, ch, 1, 1, false)
            K.drawText(bb, "deal 3", 24, x + w - cw - 20, y + h - ch - 46, cw, 30, K.WHITE, true)
        end
    end
    local function tap(tx, ty)
        local cw, ch, down, up = geo(G.bw)
        if #reserve > 0 and tx > G.bw - cw - 20 and ty > G.bh - ch - 10 then
            for i = 1, 3 do if reserve[i] then table.insert(cols[i], reserve[i]) end end
            reserve = {}; sel = nil; G.redraw(); return
        end
        local i = math.floor(tx / (cw + 8)) + 1
        if i < 1 or i > 7 then return end
        local cy, hit = 10, nil
        for j, c in ipairs(cols[i]) do
            local hh = (j == #cols[i]) and ch or (c.up and up or down)
            if ty >= cy and ty < cy + hh then hit = j end
            cy = cy + (c.up and up or down)
        end
        if sel and sel[1] ~= i then
            local mv = cols[sel[1]][sel[2]]
            local tgt = cols[i][#cols[i]]
            if (not tgt and mv.r == 13) or (tgt and tgt.up and tgt.s == mv.s and tgt.r == mv.r + 1) then
                for k = sel[2], #cols[sel[1]] do cols[i][#cols[i] + 1] = cols[sel[1]][k] end
                for k = #cols[sel[1]], sel[2], -1 do cols[sel[1]][k] = nil end
                flip()
            end
            sel = nil
            if won() then
                -- a deal is counted as won once, however often the finished board is tapped
                if not counted then counted = true; stats.won = stats.won + 1; st:saveSetting("stats", stats); st:flush() end
                G.set("You won Scorpion!")
            end
            G.redraw(won()); return
        end
        if hit and cols[i][hit].up then sel = { i, hit } else sel = nil end
        G.redraw()
    end
    setup()
    local U = K.undo(function() return { cols = cols, reserve = reserve } end, 300, function(t) cols, reserve, sel = t.cols, t.reserve, nil end)
    G = K.game{ keep = { app = "scorpion",
        get = function() if won() then return nil end return { cols = cols, reserve = reserve } end,
        set = function(t)
            -- a damaged saved deal is checked whole before use (ktkit then keeps the new deal)
            local function okCards(l)
                if type(l) ~= "table" then return false end
                for _, c in ipairs(l) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) or type(c.up) ~= "boolean" then return false end end
                return true
            end
            if type(t.cols) ~= "table" or #t.cols ~= 7 or not okCards(t.reserve) then return false end
            for i = 1, 7 do if not okCards(t.cols[i]) then return false end end
            cols, reserve, sel = t.cols, t.reserve, nil; stats.played = math.max(stats.won or 0, stats.played - 1); st:saveSetting("stats", stats); st:flush()
        end },
        title = "Scorpion", color = K.C.felt, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New deal", callback = function() U.reset(); setup(); G.set("Won " .. stats.won .. " of " .. stats.played); G.redraw(true) end },
          { text = "↶ Undo", callback = function()
            local wasWon = won() and counted
            if U.pop() then
                -- undoing a win takes it back off the score, so winning the deal again counts it once
                if wasWon and not won() then counted = false; stats.won = math.max(0, stats.won - 1); st:saveSetting("stats", stats); st:flush(); G.set("Won " .. stats.won .. " of " .. stats.played) end
                G.redraw()
            else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Scorpion", "Goal: four columns each holding one suit from King down to Ace. Move any face-up card — with every card on top of it — onto a card of the same suit one rank higher. Only Kings (with their pile) go to empty columns. Tap the face-down stack once to deal the last 3 cards onto the first three columns.") end } } } }
    G.set("Won " .. stats.won .. " of " .. stats.played); G.show()
end
