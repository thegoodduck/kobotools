-- Yukon: Solitaire where any face-up card can move with the cards on top of it
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("yukon")
    local stats = st:readSetting("stats", { played = 0, won = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "played", "won" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    local cols, found, sel, counted, G
    local function red(c) return c.s == 2 or c.s == 3 end
    local function setup()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        cols = {}
        local k = 1
        for i = 1, 7 do
            cols[i] = {}
            local n = i == 1 and 1 or (i + 4)
            for j = 1, n do local c = d[k]; k = k + 1; c.up = (j >= i); cols[i][j] = c end
        end
        found = { 0, 0, 0, 0 }
        sel, counted = nil, false
        stats.played = stats.played + 1; st:saveSetting("stats", stats); st:flush()
    end
    local function won() return found[1] + found[2] + found[3] + found[4] == 52 end
    -- a deal is counted as won once, however often the finished board is tapped
    local function countWin()
        if won() and not counted then counted = true; stats.won = stats.won + 1; st:saveSetting("stats", stats); st:flush() end
    end
    local function flipTops() for i = 1, 7 do local t = cols[i][#cols[i]]; if t then t.up = true end end end
    local function toFound(ci, idx)
        local c = cols[ci][idx]
        if idx ~= #cols[ci] or not c then return false end
        if found[c.s] == c.r - 1 then table.remove(cols[ci]); found[c.s] = c.r; flipTops(); return true end
        return false
    end
    local function status() G.set(won() and "You won Yukon!" or string.format("Foundations %d/52   Won %d/%d", found[1] + found[2] + found[3] + found[4], stats.won, stats.played)) end
    local function geo(w) local cw = math.floor(w / 7) - 8; return cw, math.floor(cw * 1.4), math.floor(cw * 0.28), math.floor(cw * 0.5) end
    -- the face-up step of column i, closer when a long column would run off the bottom of the board
    local function upStep(i, h, ch, down, up)
        local nd, nu = 0, 0
        for j = 1, #cols[i] - 1 do if cols[i][j].up then nu = nu + 1 else nd = nd + 1 end end
        if nu == 0 then return up end
        return math.max(16, math.min(up, math.floor((h - (ch + 30) - ch - 6 - nd * down) / nu)))
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw, ch, down, up = geo(w)
        for s = 1, 4 do
            local fx = x + (s + 2) * (cw + 8)
            if found[s] > 0 then K.card(bb, fx, y + 8, cw, ch, found[s], s, true) else K.rbox(bb, fx, y + 8, cw, ch, false, K.WHITE, 2, 10); K.drawText(bb, K.SUITS[s], 50, fx, y + 8, cw, ch, K.WHITE) end
        end
        for i = 1, 7 do
            local cx = x + (i - 1) * (cw + 8) + 4
            local cy = y + ch + 30
            local up = upStep(i, h, ch, down, up)
            if #cols[i] == 0 then K.rbox(bb, cx, cy, cw, ch, false, K.WHITE, 2, 10) end
            for j, c in ipairs(cols[i]) do
                local isSel = sel and sel[1] == i and j >= sel[2]
                K.card(bb, cx, cy, cw, ch, c.r, c.s, c.up, isSel)
                cy = cy + (c.up and up or down)
            end
        end
    end
    local lastTap = { 0, 0, 0 }
    local function tap(tx, ty)
        local cw, ch, down, up = geo(G.bw)
        local i = math.floor(tx / (cw + 8)) + 1
        if i < 1 or i > 7 then return end
        if ty < ch + 30 then
            if sel and sel[2] == #cols[sel[1]] and toFound(sel[1], sel[2]) then sel = nil end
            countWin()
            status(); G.redraw(won()); return
        end
        local cy = ch + 30
        local up = upStep(i, G.bh, ch, down, up)
        local hit
        for j, c in ipairs(cols[i]) do
            local hgt = (j == #cols[i]) and ch or (c.up and up or down)
            if ty >= cy and ty < cy + hgt then hit = j end
            cy = cy + (c.up and up or down)
        end
        if sel then
            local si, sj = sel[1], sel[2]
            if si ~= i then
                local moving = cols[si][sj]
                local target = cols[i][#cols[i]]
                local ok = (not target and moving.r == 13) or (target and target.up and target.r == moving.r + 1 and red(target) ~= red(moving))
                if ok then
                    for k = sj, #cols[si] do cols[i][#cols[i] + 1] = cols[si][k] end
                    for k = #cols[si], sj, -1 do cols[si][k] = nil end
                    flipTops()
                end
                sel = nil; status(); G.redraw(); return
            end
        end
        if hit and cols[i][hit].up then
            local now = os.time()
            if lastTap[1] == i and lastTap[2] == hit and now - lastTap[3] <= 1 and hit == #cols[i] then
                toFound(i, hit); sel = nil
            else sel = { i, hit } end
            lastTap = { i, hit, now }
        else sel = nil end
        countWin()
        status(); G.redraw(won())
    end
    setup()
    local U = K.undo(function() return { cols = cols, found = found } end, 300, function(t) cols, found, sel = t.cols, t.found, nil end)
    G = K.game{ keep = { app = "yukon",
        get = function() if won() then return nil end return { cols = cols, found = found } end,
        set = function(t)
            -- a damaged saved deal is dropped for a new one
            local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
            if type(t.cols) ~= "table" or #t.cols ~= 7 or type(t.found) ~= "table" then return false end
            for s = 1, 4 do if not okn(t.found[s], 0, 13) then return false end end
            for i = 1, 7 do
                if type(t.cols[i]) ~= "table" then return false end
                for _, c in ipairs(t.cols[i]) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) or type(c.up) ~= "boolean" then return false end end
            end
            cols, found, sel = t.cols, t.found, nil; stats.played = math.max(stats.won or 0, stats.played - 1); st:saveSetting("stats", stats); st:flush() end },
        title = "Yukon", color = K.C.felt, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New deal", callback = function() U.reset(); setup(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function()
            local wasWon = won() and counted
            if U.pop() then
                -- undoing a win takes it back off the score, so winning the deal again counts it once
                if wasWon and not won() then counted = false; stats.won = math.max(0, stats.won - 1); st:saveSetting("stats", stats); st:flush() end
                status(); G.redraw()
            else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Auto → foundations", callback = U.wrap(function()
            local moved = true
            while moved do moved = false for i = 1, 7 do if #cols[i] > 0 and toFound(i, #cols[i]) then moved = true end end end
            sel = nil -- the picked card may have gone home
            countWin()
            status(); G.redraw() end) },
          { text = "Rules", callback = function() K.viewer("Yukon", "Build the four foundations up by suit from Ace to King. In the tableau, put a card on one rank higher of the opposite colour — and you may move ANY face-up card together with all the cards on top of it, even if they're not in order. Only Kings go to empty columns. Select a card, then tap a column; select a top card and tap the foundation row to send it home.") end } } } }
    status(); G.show()
end
