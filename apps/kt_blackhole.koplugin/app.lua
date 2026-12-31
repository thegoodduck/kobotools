-- Black Hole: play every card into the hole, one rank up or down, from seventeen fans of three
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("blackhole")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    -- the tally survives a damaged file: unreadable counts restart at 0
    local stats = st:readSetting("stats")
    if type(stats) ~= "table" then stats = {} end
    stats.games = okn(stats.games, 0, 1e9) and stats.games or 0
    stats.wins = okn(stats.wins, 0, 1e9) and stats.wins or 0
    local wrap = st:readSetting("wrap")
    if type(wrap) ~= "boolean" then wrap = true end
    local fans, hole, hist, over, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do if not (r == 1 and s == 1) then deck[#deck + 1] = { r = r, s = s } end end end
        K.shuffle(deck)
        fans = {}
        for i = 1, 17 do fans[i] = { table.remove(deck), table.remove(deck), table.remove(deck) } end
        hole = { { r = 1, s = 1 } }
        hist, over = {}, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function save()
        if over then st:delSetting("game") else st:saveSetting("game", { fans = fans, hole = hole }) end
        st:flush()
    end
    local function top() return hole[#hole] end
    local function fits(c)
        local d = math.abs(c.r - top().r)
        return d == 1 or (wrap and d == 12)
    end
    local function playable()
        local n = 0
        for i = 1, 17 do local f = fans[i] if #f > 0 and fits(f[#f]) then n = n + 1 end end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("%d of 52 in the hole · %d playable · won %d of %d", #hole, playable(), stats.wins, stats.games))
    end
    local function checkOver()
        if #hole == 52 then
            over = "Everything fell in! ★ You win"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        elseif playable() == 0 then
            over = string.format("No more moves · %d cards in the hole · Undo or New", #hole)
        end
    end

    -- layout: four fans to a row, the last row holds fan 17 and the hole
    local GAP = 10
    local function geom(w, h)
        local fw = math.floor((w - GAP * 5) / 4)
        local rowh = math.floor((h - GAP * 6) / 5)
        local cw = math.floor(fw * 0.5)
        local ch = math.min(rowh - 6, math.floor(cw * 1.4))
        local step = math.floor((fw - cw) / 2)
        return fw, rowh, cw, ch, step
    end
    local function fanPos(i, w, h)
        local fw, rowh = geom(w, h)
        local row, col = math.floor((i - 1) / 4), (i - 1) % 4
        return GAP + col * (fw + GAP), GAP + row * (rowh + GAP)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x22, 0x22, 0x2E))
        local fw, rowh, cw, ch, step = geom(w, h)
        for i = 1, 17 do
            local fx, fy = fanPos(i, w, h)
            local f = fans[i]
            if #f == 0 then K.rbox(bb, x + fx, y + fy, cw, ch, false, K.rgb(0x4A, 0x4A, 0x5A), 2, 8) end
            for k, c in ipairs(f) do
                K.card(bb, x + fx + (k - 1) * step, y + fy, cw, ch, c.r, c.s, true)
            end
            if #f > 0 and not over and fits(f[#f]) then
                K.rbox(bb, x + fx + (#f - 1) * step - 4, y + fy - 4, cw + 8, ch + 8, false, K.C.orange, 4, 10)
            end
        end
        -- the hole: two fan slots wide, at the end of the last row
        local hx, hy = fanPos(18, w, h)
        local hw = 2 * fw + GAP
        local cx, cy = x + hx + math.floor(hw / 2), y + hy + math.floor(rowh / 2)
        K.circle(bb, cx, cy, math.floor(rowh * 0.5), K.rgb(0x40, 0x30, 0x60))
        K.circle(bb, cx, cy, math.floor(rowh * 0.42), K.rgb(0x10, 0x08, 0x18))
        local t = top()
        K.card(bb, cx - math.floor(cw / 2), cy - math.floor(ch / 2), cw, ch, t.r, t.s, true)
        K.drawText(bb, tostring(#hole), 34, x + hx + hw - 100, y + hy + math.floor(rowh / 2) - 24, 90, 48, K.C.lyellow, true)
        K.drawText(bb, "of 52", 22, x + hx + hw - 100, y + hy + math.floor(rowh / 2) + 22, 90, 34, K.C.lyellow)
        if over then
            local bx, bw, bh = x + 70, w - 140, 220
            local by = y + math.floor((h - bh) / 2)
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, #hole == 52 and "You win! ★" or "No more moves", 38, bx, by + 30, bw, 60, #hole == 52 and K.C.green or K.C.red, true)
            K.drawText(bb, string.format("%d of 52 in the hole · won %d of %d", #hole, stats.wins, stats.games), 26, bx, by + 110, bw, 40, K.DARK)
            K.drawText(bb, "Undo to try again · New for another deal", 24, bx, by + 160, bw, 40, K.C.blue)
        end
    end
    local function tap(tx, ty)
        if over then return end
        local fw, rowh = geom(G.bw, G.bh)
        for i = 1, 17 do
            local fx, fy = fanPos(i, G.bw, G.bh)
            if tx >= fx and tx < fx + fw and ty >= fy and ty < fy + rowh then
                local f = fans[i]
                if #f == 0 then return end
                local c = f[#f]
                if not fits(c) then return status("That card isn't one up or down from the hole") end
                hist[#hist + 1] = i
                table.remove(f)
                hole[#hole + 1] = c
                checkOver(); save(); status(); return G.redraw(over and true)
            end
        end
    end
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okCards(t, n0)
        if type(t) ~= "table" or #t < n0 then return false end
        for _, c in ipairs(t) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
        return true
    end
    local function okSaved(t)
        if type(t) ~= "table" or type(t.fans) ~= "table" or not okCards(t.hole, 1) then return false end
        for i = 1, 17 do if not okCards(t.fans[i], 0) then return false end end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        fans, hole, hist, over = saved.fans, saved.hole, {}, false
    else deal() end
    G = K.game{ title = "Black Hole", color = K.rgb(0x40, 0x30, 0x60), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
              local i = table.remove(hist)
              if not i then return end
              -- undoing a win takes it back off the score
              if #hole == 52 then stats.wins = math.max(0, stats.wins - 1); st:saveSetting("stats", stats) end
              table.insert(fans[i], table.remove(hole))
              over = false; save(); status(); G.redraw()
          end },
          { text = "K–A…", callback = function()
              K.choose("Can a King go on an Ace (and back)?", { (wrap and "✓ " or "") .. "Yes: K and A are next to each other", (wrap and "" or "✓ ") .. "No: stop at A and K (harder)" }, function(j)
                  wrap = j == 1
                  st:saveSetting("wrap", wrap); st:flush()
                  over = false; checkOver(); status(); G.redraw()
              end)
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d · won %d", stats.games, stats.wins)) end } } } }
    checkOver(); status(); G.show()
end
