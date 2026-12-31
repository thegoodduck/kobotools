-- Flower Garden: six beds built down regardless of suit, and a bouquet of sixteen cards free to play at any time
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("flowergarden")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- a damaged tally keeps what is readable
    if type(stats) ~= "table" then stats = {} end
    if type(stats.games) ~= "number" then stats.games = 0 end
    if type(stats.wins) ~= "number" then stats.wins = 0 end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okPile(p)
        if type(p) ~= "table" then return false end
        for _, c in ipairs(p) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
        return true
    end
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or type(t.beds) ~= "table" or #t.beds ~= 6 or not okPile(t.bouquet) or type(t.found) ~= "table" or not okn(t.moves, 0, math.huge) then return false end
        for i = 1, 6 do if not okPile(t.beds[i]) then return false end end
        for i = 1, 4 do if not okn(t.found[i], 0, 13) then return false end end
        return true
    end
    local beds, bouquet, found, sel, hist, moves, over, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        beds = {}
        for i = 1, 6 do beds[i] = {} for _ = 1, 6 do table.insert(beds[i], table.remove(deck)) end end
        bouquet = deck
        table.sort(bouquet, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.s < b.s end)
        found = { 0, 0, 0, 0 }
        sel, hist, moves, over = nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local b = {}
        for i = 1, 6 do b[i] = {} for k, x in ipairs(beds[i]) do b[i][k] = x end end
        local q = {}
        for k, x in ipairs(bouquet) do q[k] = x end
        return { beds = b, bouquet = q, found = { found[1], found[2], found[3], found[4] }, moves = moves }
    end
    local function restore(s) beds, bouquet, found, moves = s.beds, s.bouquet, s.found, s.moves end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function home() return found[1] + found[2] + found[3] + found[4] end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("Home %d/52 · bouquet %d · moves %d · won %d of %d", home(), #bouquet, moves, stats.wins, stats.games))
    end
    local function checkOver()
        if home() == 52 then
            over = "You win! ★ Every flower picked"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    -- the picked card
    local function selCard()
        if not sel then return end
        if sel.bed then return beds[sel.bed][#beds[sel.bed]] end
        return bouquet[sel.q]
    end
    local function takeSel()
        if sel.bed then return table.remove(beds[sel.bed]) end
        return table.remove(bouquet, sel.q)
    end
    local function canHome(c) return c and found[c.s] == c.r - 1 end
    local function canBed(c, i)
        local t = beds[i][#beds[i]]
        return not t or t.r == c.r + 1
    end

    -- ---------------------------------------------------------------- layout
    local GAP = 8
    local function geom(w, h)
        local sw = math.floor((w - GAP * 9) / 8) -- top row: 4 foundations at the right; bouquet rows of 8
        local sh = math.floor(sw * 1.4)
        local cw = math.floor((w - GAP * 7) / 6)
        local ch = math.floor(cw * 1.4)
        local bedTop = 10 + sh + 20
        local bqTop = h - 2 * (sh + GAP) - 4
        return sw, sh, cw, ch, bedTop, bqTop
    end
    local function foundX(s, sw, w) return w - (5 - s) * (sw + GAP) end
    local function bedX(i, cw) return GAP + (i - 1) * (cw + GAP) end
    local function bqPos(k, sw, sh, bqTop)
        local row, col = math.floor((k - 1) / 8), (k - 1) % 8
        return GAP + col * (sw + GAP), bqTop + row * (sh + GAP)
    end
    local function stepOf(i, ch, bedTop, bqTop)
        local n = #beds[i]
        local step = math.floor(ch * 0.32)
        if n > 1 then step = math.min(step, math.floor((bqTop - 16 - bedTop - ch) / (n - 1))) end
        return math.max(step, 22)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x3A, 0x6A, 0x2A))
        local sw, sh, cw, ch, bedTop, bqTop = geom(w, h)
        local cur = selCard()
        K.drawTextL(bb, "Flower Garden", 30, x + GAP + 6, y + 30, K.C.lyellow, true)
        K.drawTextL(bb, "beds: build down, any suit", 20, x + GAP + 6, y + 80, K.rgb(0xD8, 0xE8, 0xC8))
        K.drawTextL(bb, "bouquet: play any card", 20, x + GAP + 6, y + 110, K.rgb(0xD8, 0xE8, 0xC8))
        for s = 1, 4 do
            local fx = x + foundX(s, sw, w)
            if found[s] > 0 then K.card(bb, fx, y + 10, sw, sh, found[s], s, true)
            else
                K.rbox(bb, fx, y + 10, sw, sh, false, K.C.lyellow, 3, 8)
                K.drawText(bb, K.SUITS and K.SUITS[s] or ({ "♠", "♥", "♦", "♣" })[s], math.floor(sw * 0.4), fx, y + 10, sw, sh, K.C.lyellow, true)
            end
        end
        for i = 1, 6 do
            local bx = x + bedX(i, cw)
            local step = stepOf(i, ch, bedTop, bqTop)
            if #beds[i] == 0 then K.rbox(bb, bx, y + bedTop, cw, ch, false, K.rgb(0x7A, 0xA8, 0x6A), 2, 8) end
            for k, c in ipairs(beds[i]) do
                local isSel = sel and sel.bed == i and k == #beds[i]
                K.card(bb, bx, y + bedTop + (k - 1) * step, cw, ch, c.r, c.s, true, isSel)
            end
        end
        for k, c in ipairs(bouquet) do
            local px, py = bqPos(k, sw, sh, bqTop)
            K.card(bb, x + px, y + py, sw, sh, c.r, c.s, true, sel and sel.q == k)
        end
        -- hint where the picked card can go
        if cur then
            if canHome(cur) then K.rbox(bb, x + foundX(cur.s, sw, w) - 4, y + 6, sw + 8, sh + 8, false, K.C.orange, 5, 10) end
            for i = 1, 6 do
                if not (sel.bed == i) and canBed(cur, i) then
                    local step = stepOf(i, ch, bedTop, bqTop)
                    local n = math.max(#beds[i], 1)
                    K.rbox(bb, x + bedX(i, cw) - 4, y + bedTop + (n - 1) * step - 4, cw + 8, ch + 8, false, K.C.orange, 5, 10)
                end
            end
        end
        if over then
            local bx, bw, bh = x + 80, w - 160, 260
            local by = y + math.floor((h - bh) / 2)
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, over, 36, bx, by + 40, bw, 60, K.C.green, true)
            K.drawText(bb, string.format("%d moves · won %d of %d", moves, stats.wins, stats.games), 26, bx, by + 120, bw, 40, K.DARK)
            K.drawText(bb, "New for another game", 26, bx, by + 180, bw, 40, K.C.blue, true)
        end
    end
    local function hit(tx, ty)
        local sw, sh, cw, ch, bedTop, bqTop = geom(G.bw, G.bh)
        if ty < bedTop - 6 then
            for s = 1, 4 do local fx = foundX(s, sw, G.bw) if tx >= fx and tx < fx + sw then return { found = s } end end
            return
        end
        if ty >= bqTop - 4 then
            for k = 1, #bouquet do
                local px, py = bqPos(k, sw, sh, bqTop)
                if tx >= px and tx < px + sw + GAP and ty >= py and ty < py + sh + GAP then return { q = k } end
            end
            return
        end
        local i = math.floor((tx - GAP / 2) / (cw + GAP)) + 1
        if i >= 1 and i <= 6 then return { bed = i } end
    end
    local function after() moves = moves + 1; checkOver(); save(); status(); G.redraw(over and true) end
    local function sendHome()
        local c = selCard()
        if not canHome(c) then return false end
        push(); takeSel(); found[c.s] = c.r; sel = nil
        after()
        return true
    end
    local function tap(tx, ty)
        if over then return end
        local t = hit(tx, ty)
        if not t then sel = nil; status(); return G.redraw() end
        if sel then
            local c = selCard()
            local same = (t.bed and sel.bed == t.bed) or (t.q and sel.q == t.q)
            if same then
                -- tap again: send it home if it fits, else drop the selection
                if not sendHome() then sel = nil; status("It can't go home yet"); G.redraw() end
                return
            end
            if t.found then
                if t.found == c.s and sendHome() then return end
                sel = nil; status("That card can't go home yet"); return G.redraw()
            end
            if t.bed then
                if canBed(c, t.bed) then
                    push(); takeSel(); table.insert(beds[t.bed], c); sel = nil
                    return after()
                end
                -- not a legal move: pick that bed's card instead
                if #beds[t.bed] > 0 then sel = { bed = t.bed }; status(); return G.redraw() end
                sel = nil; status(); return G.redraw()
            end
            if t.q then sel = { q = t.q }; status(); return G.redraw() end
            return
        end
        if t.bed and #beds[t.bed] > 0 then sel = { bed = t.bed }
        elseif t.q then sel = { q = t.q } end
        status(); G.redraw()
    end
    local function autoHome()
        local moved = true
        local any = false
        while moved do
            moved = false
            for i = 1, 6 do
                local c = beds[i][#beds[i]]
                if canHome(c) then
                    if not any then push() end
                    any = true
                    table.remove(beds[i]); found[c.s] = c.r; moved = true
                end
            end
            for k = #bouquet, 1, -1 do
                local c = bouquet[k]
                if canHome(c) then
                    if not any then push() end
                    any = true
                    table.remove(bouquet, k); found[c.s] = c.r; moved = true
                end
            end
        end
        sel = nil
        if any then after() else status("Nothing can go home right now"); G.redraw() end
    end
    local saved = st:readSetting("game")
    local ok = false
    if okSaved(saved) then
        ok = pcall(restore, saved)
        ok = ok and #beds == 6
    end
    if ok then sel, hist, over = nil, {}, false else deal() end
    G = K.game{ title = "Flower Garden", color = K.rgb(0x3A, 0x6A, 0x2A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
              local s = table.remove(hist)
              if not s then return end
              restore(s); sel = nil; over = false; save(); status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome },
          { text = "Stats", callback = function() K.info(string.format("Games %d · won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
