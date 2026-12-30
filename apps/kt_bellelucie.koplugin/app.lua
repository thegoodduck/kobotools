-- La Belle Lucie: fan patience: eighteen fans built down in suit, two redeals and one merci draw
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bellelucie")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    -- the tally survives a damaged file: unreadable counts restart at 0
    local stats = st:readSetting("stats")
    if type(stats) ~= "table" then stats = {} end
    stats.games = okn(stats.games, 0, 1e9) and stats.games or 0
    stats.wins = okn(stats.wins, 0, 1e9) and stats.wins or 0
    local NF = 18
    local fans, found, redeals, merci, mercyMode, sel, hist, over, G
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }

    local function layout(cards)
        fans = {}
        for i = 1, NF do fans[i] = {} end
        local f = 1
        for _, c in ipairs(cards) do
            if #fans[f] == 3 then f = f + 1 end
            table.insert(fans[f], c)
        end
    end
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        layout(deck)
        found = { 0, 0, 0, 0 }
        redeals, merci, mercyMode, sel, hist, over = 2, true, false, nil, {}, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local f = {}
        for i = 1, NF do f[i] = {} for k, c in ipairs(fans[i]) do f[i][k] = c end end
        return { fans = f, found = { found[1], found[2], found[3], found[4] }, redeals = redeals, merci = merci }
    end
    local function restore(s) fans, found, redeals, merci = s.fans, s.found, s.redeals, s.merci end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function home() return found[1] + found[2] + found[3] + found[4] end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function checkOver()
        if home() == 52 then
            over = "You win! ★ All 52 cards home"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        if mercyMode then return G.set("Merci: tap any buried card to bring it to the top of its fan") end
        G.set(string.format("Home %d/52 · redeals left %d · merci %s · won %d of %d", home(), redeals, merci and "unused" or "used", stats.wins, stats.games))
    end

    -- ---------------------------------------------------------------- layout: fans 4 per row; the foundations
    -- sit in the free end of the last row (fans 17 and 18 leave two slots)
    local function geom(w, h)
        local fw = math.floor((w - 20) / 4)
        local cw = math.floor(fw * 0.44)
        local ch = math.floor(cw * 1.4)
        local off = math.floor((fw - cw - 12) / 2)
        return fw, cw, ch, off
    end
    -- a fan longer than three closes up so it stays inside its own slot (it ran over the next fan)
    local function fanOff(n, fw, cw, off) if n <= 3 then return off end return math.max(10, math.floor((fw - cw - 12) / (n - 1))) end
    local function fanXY(i, w)
        local fw, _, ch = geom(w)
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
        return 10 + col * fw, 10 + row * (ch + 18)
    end
    local function foundXY(s, w)
        local fw, cw, ch = geom(w)
        return 10 + (2 + math.floor((s - 1) / 2)) * fw + ((s - 1) % 2) * (cw + 8), 10 + 4 * (ch + 18)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2E, 0x5E, 0x8E))
        local fw, cw, ch, off = geom(w, h)
        for s = 1, 4 do
            local fx, fy = foundXY(s, w)
            if found[s] > 0 then K.card(bb, x + fx, y + fy, cw, ch, found[s], s, true)
            else
                K.rbox(bb, x + fx, y + fy, cw, ch, false, K.rgb(0x6A, 0x90, 0xB8), 2, 10)
                K.drawText(bb, K.SUITS[s], math.floor(cw * 0.5), x + fx, y + fy, cw, ch, K.rgb(0x6A, 0x90, 0xB8), true)
            end
        end
        for i = 1, NF do
            local fx, fy = fanXY(i, w)
            local n = #fans[i]
            if n == 0 then K.rbox(bb, x + fx, y + fy, cw, ch, false, K.rgb(0x4A, 0x78, 0xA6), 2, 10) end
            local off = fanOff(n, fw, cw, off)
            for k, c in ipairs(fans[i]) do
                local top = k == n
                K.card(bb, x + fx + (k - 1) * off, y + fy, cw, ch, c.r, c.s, true, (sel and sel.fan == i and sel.k == k) or false)
                if not top and mercyMode then K.rbox(bb, x + fx + (k - 1) * off, y + fy, off, ch, false, K.C.yellow, 4, 6) end
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function fanAt(tx, ty)
        local fw, cw, ch, off = geom(G.bw, G.bh)
        for i = 1, NF do
            local fx, fy = fanXY(i, G.bw)
            if tx >= fx - 5 and tx < fx + fw - 5 and ty >= fy - 10 and ty < fy + ch + 20 then
                local n = #fans[i]
                local off = fanOff(n, fw, cw, off)
                local k = math.max(1, math.min(n, math.floor((tx - fx) / math.max(1, off)) + 1)) -- the margin left of a fan is its first card
                return i, k
            end
        end
    end
    local function toFound(i)
        local c = fans[i][#fans[i]]
        if c and found[c.s] == c.r - 1 then
            push()
            table.remove(fans[i])
            found[c.s] = c.r
            return true
        end
    end
    local function after() sel = nil; checkOver(); save(); status(); G.redraw() end
    local function tap(tx, ty)
        if over then return end
        local fw, _, ch = geom(G.bw, G.bh)
        if ty >= 10 + 4 * (ch + 18) and tx >= 10 + 2 * fw then
            -- the foundation row: send the selected card home
            if sel and toFound(sel.fan) then return after() end
            sel = nil; status(); return G.redraw()
        end
        local i, k = fanAt(tx, ty)
        if not i then sel = nil; status(); return G.redraw() end
        local n = #fans[i]
        if mercyMode then
            if n > 0 and k < n then
                push()
                local c = table.remove(fans[i], k)
                table.insert(fans[i], c)
                merci, mercyMode = false, false
                return after()
            end
            mercyMode = false
            return status() or G.redraw()
        end
        if sel then
            if sel.fan == i then
                if toFound(i) then return after() end
                sel = nil; status(); return G.redraw()
            end
            local c = fans[sel.fan][#fans[sel.fan]]
            local d = fans[i][#fans[i]]
            if d and d.s == c.s and d.r == c.r + 1 then
                push()
                table.remove(fans[sel.fan])
                table.insert(fans[i], c)
                return after()
            end
            sel = nil
        end
        if n > 0 then sel = { fan = i, k = n } end
        status(); G.redraw()
    end
    local function autoHome()
        if over then return end
        local any = true
        while any do
            any = false
            for i = 1, NF do if toFound(i) then any = true end end
        end
        after()
    end

    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or type(t.fans) ~= "table" or type(t.found) ~= "table" then return false end
        if not okn(t.redeals, 0, 2) or type(t.merci) ~= "boolean" then return false end
        for i = 1, 4 do if not okn(t.found[i], 0, 13) then return false end end
        for i = 1, NF do
            if type(t.fans[i]) ~= "table" then return false end
            for _, c in ipairs(t.fans[i]) do if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) then return false end end
        end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        restore(saved)
        mercyMode, sel, hist, over = false, nil, {}, false
    else deal() end
    G = K.game{ title = "La Belle Lucie", color = K.rgb(0x2E, 0x5E, 0x8E), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); sel, mercyMode, over = nil, false, false
            save(); status(); G.redraw()
          end },
          { text = "Redeal", callback = function()
            if over then return end
            if redeals == 0 then return status("No redeals left: two per game") end
            push()
            local cards = {}
            for i = 1, NF do for _, c in ipairs(fans[i]) do cards[#cards + 1] = c end end
            K.shuffle(cards)
            layout(cards)
            redeals = redeals - 1
            after()
            G.redraw(true)
          end },
          { text = "Merci", callback = function()
            if over then return end
            if not merci then return status("The merci is used: one per game") end
            mercyMode = not mercyMode
            sel = nil
            status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome } } } }
    status(); G.show()
end
