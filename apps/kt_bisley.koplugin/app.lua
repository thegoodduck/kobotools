-- Bisley: Aces build up and Kings build down in suit until they meet; thirteen columns build up or down in suit
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bisley")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    local cols, up, down, sel, hist, over, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 2, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        cols = {}
        -- the first four columns (under the aces) get three cards, the other nine four
        for i = 1, 13 do
            cols[i] = {}
            for _ = 1, (i <= 4 and 3 or 4) do table.insert(cols[i], table.remove(deck)) end
        end
        up, down = { 1, 1, 1, 1 }, { 0, 0, 0, 0 }
        sel, hist, over = nil, {}, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local c = {}
        for i = 1, 13 do c[i] = {} for k, x in ipairs(cols[i]) do c[i][k] = x end end
        return { cols = c, up = { up[1], up[2], up[3], up[4] }, down = { down[1], down[2], down[3], down[4] } }
    end
    local function restore(s) cols, up, down = s.cols, s.up, s.down end
    local function push() hist[#hist + 1] = snapshot() if #hist > 400 then table.remove(hist, 1) end end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    -- down[s] = 0 while the King hasn't come home, else the rank on the King pile
    local function home()
        local n = 0
        for s = 1, 4 do n = n + up[s] + (down[s] > 0 and 14 - down[s] or 0) end
        return n
    end
    local function homeSpot(c)
        local s = c.s
        if c.r == up[s] + 1 and (down[s] == 0 or c.r < down[s]) then return "up" end
        if down[s] == 0 and c.r == 13 then return "down" end
        if down[s] > 0 and c.r == down[s] - 1 and c.r > up[s] then return "down" end
    end
    local function fitsOn(c, i)
        local t = cols[i][#cols[i]]
        return t and t.s == c.s and math.abs(t.r - c.r) == 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("Home %d/52 · won %d of %d%s", home(), stats.wins, stats.games, sel and " · tap where it goes" or ""))
    end
    -- stuck: no card can go home or onto another column
    local function anyMove()
        for i = 1, 13 do
            local c = cols[i][#cols[i]]
            if c then
                if homeSpot(c) then return true end
                for j = 1, 13 do if j ~= i and fitsOn(c, j) then return true end end
            end
        end
        return false
    end
    local function checkOver()
        if home() == 52 then
            over = "You win! ★ Every suit is home"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        elseif not anyMove() then
            over = string.format("No moves left · %d of 52 home · Undo or New", home())
        end
    end

    -- layout: foundations (Aces, then Kings) on top, then columns 1–7 and 8–13
    local GAP = 8
    local function geom(w, h)
        local fw = math.floor((w - GAP * 9) / 8)
        local fh = math.floor(fw * 1.4)
        local cw = math.floor((w - GAP * 8) / 7)
        local ch = math.floor(cw * 1.4)
        local band = math.floor((h - fh - 30) / 2)
        return fw, fh, cw, ch, band
    end
    local function colPos(i, w, h)
        local fw, fh, cw, ch, band = geom(w, h)
        if i <= 7 then return GAP + (i - 1) * (cw + GAP), fh + 24 end
        return GAP + (i - 8) * (cw + GAP) + math.floor((cw + GAP) / 2), fh + 24 + band
    end
    local function stepOf(i, w, h)
        local _, _, _, ch, band = geom(w, h)
        local n = #cols[i]
        if n <= 1 then return 0 end
        -- a long column closes up to stay inside its band (a column holds at most 15 cards: 3 dealt
        -- plus a run of 12 in one suit), so the top band never runs onto the lower one
        return math.max(8, math.min(math.floor(ch * 0.3), math.floor((band - ch - 10) / (n - 1))))
    end
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x4A, 0x6A))
        local fw, fh, cw, ch = geom(w, h)
        for s = 1, 4 do
            local ax = x + GAP + (s - 1) * (fw + GAP)
            K.card(bb, ax, y + 8, fw, fh, up[s], s, true)
            local kx = x + GAP + (s + 3) * (fw + GAP)
            if down[s] > 0 then K.card(bb, kx, y + 8, fw, fh, down[s], s, true)
            else
                K.rbox(bb, kx, y + 8, fw, fh, false, K.rgb(0x7A, 0x9A, 0xBA), 2, 8)
                K.drawText(bb, "K" .. SUITCH[s], math.floor(fw * 0.3), kx, y + 8, fw, fh, K.rgb(0x9A, 0xBA, 0xDA), true)
            end
            if up[s] + 1 == down[s] then K.rbox(bb, ax - 3, y + 5, fw + 6, fh + 6, false, K.C.green, 4, 10) end
        end
        local cur = sel and cols[sel][#cols[sel]]
        for i = 1, 13 do
            local px, py = colPos(i, w, h)
            local step = stepOf(i, w, h)
            if #cols[i] == 0 then K.rbox(bb, x + px, y + py, cw, ch, false, K.rgb(0x5A, 0x7A, 0x9A), 2, 8) end
            for k, c in ipairs(cols[i]) do
                K.card(bb, x + px, y + py + (k - 1) * step, cw, ch, c.r, c.s, true, sel == i and k == #cols[i])
            end
            if cur and i ~= sel and fitsOn(cur, i) then
                K.rbox(bb, x + px - 4, y + py + (#cols[i] - 1) * step - 4, cw + 8, ch + 8, false, K.C.orange, 5, 10)
            end
        end
        if cur then
            local spot = homeSpot(cur)
            if spot then
                local fx = x + GAP + (cur.s - 1 + (spot == "down" and 4 or 0)) * (fw + GAP)
                K.rbox(bb, fx - 4, y + 4, fw + 8, fh + 8, false, K.C.orange, 5, 10)
            end
        end
        if over then
            local bx, bw, bh = x + 70, w - 140, 220
            local by = y + math.floor((h - bh) / 2)
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, home() == 52 and "You win! ★" or "No moves left", 38, bx, by + 30, bw, 60, home() == 52 and K.C.green or K.C.red, true)
            K.drawText(bb, string.format("%d of 52 home · won %d of %d", home(), stats.wins, stats.games), 26, bx, by + 110, bw, 40, K.DARK)
            K.drawText(bb, "Undo to try again · New for another deal", 24, bx, by + 160, bw, 40, K.C.blue)
        end
    end
    local function after() sel = nil; checkOver(); save(); status(); G.redraw(over and true) end
    local function sendHome(i)
        local c = cols[i][#cols[i]]
        local spot = c and homeSpot(c)
        if not spot then return false end
        push(); table.remove(cols[i])
        if spot == "up" then up[c.s] = c.r else down[c.s] = c.r end
        after()
        return true
    end
    local function hit(tx, ty)
        local fw, fh, cw = geom(G.bw, G.bh)
        if ty < fh + 16 then
            local k = math.floor((tx - GAP) / (fw + GAP)) + 1
            if k >= 1 and k <= 8 then return { found = k } end
            return
        end
        for i = 1, 13 do
            local px, py = colPos(i, G.bw, G.bh)
            local bottom = py + (#cols[i] - 1) * stepOf(i, G.bw, G.bh) + math.floor(cw * 1.4)
            if tx >= px and tx < px + cw + GAP and ty >= py - 10 and ty < math.max(bottom, py + math.floor(cw * 1.4)) + 10 then return { col = i } end
        end
    end
    local function tap(tx, ty)
        if over then return end
        local t = hit(tx, ty)
        if not t then sel = nil; status(); return G.redraw() end
        if sel then
            local c = cols[sel][#cols[sel]]
            if t.found then
                local s = (t.found - 1) % 4 + 1
                if s == c.s and sendHome(sel) then return end
                sel = nil; status("That card can't go home yet"); return G.redraw()
            end
            if t.col == sel then
                -- tap a picked card again: home if it can go, else drop it
                if not sendHome(sel) then sel = nil; status("It can't go home yet"); G.redraw() end
                return
            end
            if fitsOn(c, t.col) then
                push(); table.insert(cols[t.col], table.remove(cols[sel]))
                return after()
            end
            if #cols[t.col] > 0 then sel = t.col; status(); return G.redraw() end
            sel = nil; status("Empty columns stay empty in Bisley"); return G.redraw()
        end
        if t.col and #cols[t.col] > 0 then sel = t.col; status(); G.redraw() end
    end
    local function autoHome()
        local any, moved = false, true
        while moved do
            moved = false
            for i = 1, 13 do
                local c = cols[i][#cols[i]]
                local spot = c and homeSpot(c)
                if spot then
                    if not any then push() end
                    any = true
                    table.remove(cols[i])
                    if spot == "up" then up[c.s] = c.r else down[c.s] = c.r end
                    moved = true
                end
            end
        end
        if any then after() else sel = nil; status("Nothing can go home right now"); G.redraw() end
    end
    local saved = st:readSetting("game")
    local ok = false
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okSaved(t)
        if type(t) ~= "table" or type(t.cols) ~= "table" or type(t.up) ~= "table" or type(t.down) ~= "table" then return false end
        for i = 1, 4 do if not okn(t.up[i], 1, 13) or not okn(t.down[i], 0, 13) then return false end end
        for i = 1, 13 do
            if type(t.cols[i]) ~= "table" then return false end
            for _, c in ipairs(t.cols[i]) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
        end
        return true
    end
    if okSaved(saved) then
        ok = pcall(restore, saved)
        ok = ok and #cols == 13
    end
    if ok then sel, hist, over = nil, {}, false else deal() end
    G = K.game{ title = "Bisley", color = K.rgb(0x2A, 0x4A, 0x6A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
              local s = table.remove(hist)
              if not s then return end
              if home() == 52 then stats.wins = math.max(0, stats.wins - 1); st:saveSetting("stats", stats) end
              restore(s); sel = nil; over = false; save(); status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome },
          { text = "Stats", callback = function() K.info(string.format("Games %d · won %d", stats.games, stats.wins)) end } } } }
    checkOver(); status(); G.show()
end
