-- Beleaguered Castle: Open solitaire: every card is face up; move cards between rows to build the four foundations
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("castle")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local wins = st:readSetting("wins", 0)
    if not okn(wins, 0, 1e9) then wins = 0 end -- a damaged count restarts at 0
    local rows, found, sel, moves, hist, G, over
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 2, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        rows, found = {}, { 1, 1, 1, 1 } -- aces start on the foundations
        for i = 1, 8 do rows[i] = {} end
        for i, c in ipairs(deck) do table.insert(rows[(i - 1) % 8 + 1], c) end
        sel, moves, hist, over = nil, 0, {}, false
    end
    local function snapshot() local r = {} for i = 1, 8 do r[i] = {} for k, c in ipairs(rows[i]) do r[i][k] = c end end return { r, { found[1], found[2], found[3], found[4] }, moves } end
    local function status() G.set(over or string.format("Moves %d · foundations %d/52 · wins %d", moves, found[1] + found[2] + found[3] + found[4], wins)) end
    local function geom(w, h) return math.floor((w - 40) / 2), math.floor(math.min(200, (h - 160) / 4)) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x4E, 0x7A))
        local cw = math.floor((w - 100) / 4)
        for s = 1, 4 do
            local fx = x + 20 + (s - 1) * (cw + 20)
            K.card(bb, fx, y + 10, cw, 120, found[s], s, true, false)
        end
        local half, rh = geom(w, h)
        local cardw = math.floor(half / 5.2)
        for i = 1, 8 do
            local left = i <= 4
            local ry = y + 150 + ((i - 1) % 4) * rh
            local rx = left and (x + 20) or (x + 20 + half)
            K.fill(bb, rx, ry + 4, half - 10, rh - 8, K.rgb(0x22, 0x40, 0x66))
            local n = #rows[i]
            local step = n > 1 and math.min(cardw * 0.62, (half - 20 - cardw) / (n - 1)) or 0
            for k, c in ipairs(rows[i]) do
                local cx = left and (rx + (k - 1) * step) or (rx + half - 20 - cardw - (k - 1) * step)
                K.card(bb, cx, ry + 8, cardw, rh - 16, c.r, c.s, true, sel == i and k == n)
                if not left and k < n then
                    -- right-hand rows fan towards the middle, so only each card's right edge shows:
                    -- give it a second index there (rank over suit), like a real card's other corner
                    local sw = math.floor(step)
                    local px = math.max(18, math.min(math.floor(cardw * 0.3), math.floor(sw * 0.7)))
                    local col = K.suitColor(c.s)
                    local bx = cx + cardw - sw - 2
                    K.drawText(bb, ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[c.r], px, bx, ry + 12, sw, px + 4, col, true)
                    K.drawText(bb, K.SUITS[c.s], px, bx, ry + 14 + px, sw, px + 4, col)
                end
            end
        end
    end
    local function rowAt(tx, ty)
        local half, rh = geom(G.bw, G.bh)
        if ty < 150 then
            local cw = math.floor((G.bw - 100) / 4)
            local s = math.floor((tx - 20) / (cw + 20)) + 1
            if s >= 1 and s <= 4 then return "f" .. s end
            return nil
        end
        local r = math.floor((ty - 150) / rh)
        if r < 0 or r > 3 then return nil end
        return tx < 20 + half and (r + 1) or (r + 5)
    end
    local function autoplay()
        local moved = true
        while moved do
            moved = false
            for i = 1, 8 do
                local c = rows[i][#rows[i]]
                if c and found[c.s] == c.r - 1 then
                    local mn = math.min(found[1], found[2], found[3], found[4])
                    if c.r <= mn + 2 then found[c.s] = c.r; table.remove(rows[i]); moved = true end
                end
            end
        end
    end
    local function tap(tx, ty)
        if over then return end
        local t = rowAt(tx, ty)
        if not t then return end
        if not sel then
            if type(t) == "number" and #rows[t] > 0 then sel = t end
            G.redraw() return
        end
        local c = rows[sel][#rows[sel]]
        local ok = false
        if type(t) == "string" then
            local s = tonumber(t:sub(2))
            if c.s == s and found[s] == c.r - 1 then hist[#hist + 1] = snapshot(); found[s] = c.r; table.remove(rows[sel]); ok = true end
        elseif t ~= sel then
            local top = rows[t][#rows[t]]
            if not top or top.r == c.r + 1 then hist[#hist + 1] = snapshot(); table.insert(rows[t], table.remove(rows[sel])); ok = true end
        end
        -- tapping the same row sends its card home if possible
        if t == sel and found[c.s] == c.r - 1 then hist[#hist + 1] = snapshot(); found[c.s] = c.r; table.remove(rows[sel]); ok = true end
        sel = nil
        if ok then moves = moves + 1; autoplay() end
        if found[1] + found[2] + found[3] + found[4] == 52 then over = "Castle taken in " .. moves .. " moves! ★"; wins = wins + 1; st:saveSetting("wins", wins); st:flush() end
        status(); G.redraw(over ~= false)
    end
    deal(); autoplay()
    G = K.game{ keep = { app = "castle",
        get = function() if over then return nil end return { r = rows, f = found, m = moves } end,
        set = function(t)
            -- a damaged saved deal is checked whole before use (ktkit then deals a new one)
            if type(t.r) ~= "table" or #t.r ~= 8 or type(t.f) ~= "table" or #t.f ~= 4 then return false end
            for i = 1, 4 do if not okn(t.f[i], 1, 13) then return false end end
            for i = 1, 8 do
                if type(t.r[i]) ~= "table" then return false end
                for _, c in ipairs(t.r[i]) do if type(c) ~= "table" or not okn(c.r, 2, 13) or not okn(c.s, 1, 4) then return false end end
            end
            rows, found, moves, sel, hist, over = t.r, t.f, okn(t.m, 0, 1e9) and t.m or 0, nil, {}, false
        end },
        title = "Beleaguered Castle", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
              local h = table.remove(hist)
              if not h then return end
              -- undoing the winning move takes the win back, so winning the deal again counts it once
              if over then wins = math.max(0, wins - 1); st:saveSetting("wins", wins); st:flush() end
              rows, found, moves = h[1], h[2], h[3]; over = false; sel = nil; status(); G.redraw()
          end },
          { text = "New deal", callback = function() deal(); autoplay(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Beleaguered Castle", "The four aces start on the foundations at the top. Build each up by suit to the King.\n\nAll cards are dealt face up in eight rows. Only the outer card of each row (nearest the middle) can move: onto a foundation, onto a row whose outer card is one rank higher (any suit), or into an empty row.\n\nTap a row to pick its outer card, then tap where it goes. Tap the same row twice to send a card home. Safe cards go home automatically.") end } } } }
    status(); G.show()
end
