-- Gaps (Montana): four rows of thirteen, aces out; fill each gap with the next card of the suit on its left
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("gaps")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local R, C = 4, 13
    local grid, deals, hist, over, flash, G
    -- grid[r][c] = card {r, s} or false (a gap)

    local function fixedLen(r)
        -- cards already in place from the left: 2, 3, 4 … of one suit
        local row = grid[r]
        local first = row[1]
        if not first or first.r ~= 2 then return 0 end
        local n = 1
        while n < C - 1 and row[n + 1] and row[n + 1].s == first.s and row[n + 1].r == n + 2 do n = n + 1 end
        return n
    end
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        grid = {}
        for r = 1, R do
            grid[r] = {}
            for c = 1, C do
                local card = table.remove(deck)
                grid[r][c] = card.r ~= 1 and card or false
            end
        end
        deals, hist, over, flash = 1, {}, false, nil
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local g = {}
        for r = 1, R do g[r] = {} for c = 1, C do g[r][c] = grid[r][c] end end
        return { grid = g, deals = deals }
    end
    local function restore(s) grid, deals = s.grid, s.deals end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    -- the card that may fill gap (r, c), or nil
    local function wanted(r, c)
        if c == 1 then return "two" end
        local left = grid[r][c - 1]
        if not left or left.r == 13 then return nil end
        return { r = left.r + 1, s = left.s }
    end
    local function find(card)
        for r = 1, R do for c = 1, C do local x = grid[r][c] if x and x.r == card.r and x.s == card.s then return r, c end end end
    end
    local function anyMove()
        for r = 1, R do for c = 1, C do
            if not grid[r][c] then
                local w = wanted(r, c)
                if w == "two" then
                    -- a 2 not already first in its row
                    for rr = 1, R do for cc = 2, C do local x = grid[rr][cc] if x and x.r == 2 then return true end end end
                elseif w then return true end
            end
        end end
        return false
    end
    local function placed() local n = 0 for r = 1, R do n = n + fixedLen(r) end return n end
    local function checkOver()
        if placed() == 48 then
            over = "You win! ★ Every suit in order"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        local stuck = not anyMove()
        G.set(string.format("In place %d/48 · deal %d of 3 · won %d of %d%s", placed(), deals, stats.wins, stats.games,
            stuck and (deals < 3 and " · stuck: Redeal" or " · no moves left") or ""))
    end

    local function geom(w, h)
        local cw = math.floor((w - 20 - (C - 1) * 4) / C)
        local ch = math.floor(cw * 1.6)
        local gap = 40
        local oy = math.floor((h - (R * ch + (R - 1) * gap)) / 2)
        return cw, ch, gap, oy
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw, ch, gap, oy = geom(w, h)
        for r = 1, R do
            local fixed = fixedLen(r)
            for c = 1, C do
                local cx, cy = x + 10 + (c - 1) * (cw + 4), y + oy + (r - 1) * (ch + gap)
                local card = grid[r][c]
                if card then
                    K.card(bb, cx, cy, cw, ch, card.r, card.s, true, flash and flash[1] == r and flash[2] == c)
                    if c <= fixed then K.fill(bb, cx + 4, cy + ch + 4, cw - 8, 6, K.C.lgreen) end
                else
                    local wnt = wanted(r, c)
                    local dead = not wnt
                    K.rbox(bb, cx, cy, cw, ch, false, dead and K.rgb(0x80, 0x40, 0x40) or K.C.lyellow, 3, 8)
                    if wnt == "two" then K.drawText(bb, "2", math.floor(cw * 0.5), cx, cy, cw, ch, K.C.lyellow, true)
                    elseif wnt then
                        local label = ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[wnt.r]
                        K.drawText(bb, label, math.floor(cw * 0.36), cx, cy + math.floor(ch * 0.18), cw, math.floor(ch * 0.3), K.C.lyellow, true)
                        K.drawText(bb, K.SUITS[wnt.s], math.floor(cw * 0.4), cx, cy + math.floor(ch * 0.48), cw, math.floor(ch * 0.34), K.C.lyellow, true)
                    else
                        K.drawText(bb, "✕", math.floor(cw * 0.4), cx, cy, cw, ch, K.rgb(0x80, 0x40, 0x40), true)
                    end
                end
            end
        end
    end
    local function at(tx, ty)
        local cw, ch, gap, oy = geom(G.bw, G.bh)
        local c = math.floor((tx - 10) / (cw + 4)) + 1
        local r = math.floor((ty - oy + gap / 2) / (ch + gap)) + 1
        if r >= 1 and r <= R and c >= 1 and c <= C then return r, c end
    end
    local function moveInto(r, c, fr, fc)
        push()
        grid[r][c] = grid[fr][fc]
        grid[fr][fc] = false
        flash = { r, c }
        checkOver(); save(); status(); G.redraw()
    end
    local function tap(tx, ty)
        if over then return end
        local r, c = at(tx, ty)
        if not r then return end
        flash = nil
        local card = grid[r][c]
        if not card then
            -- a gap: bring in the card it wants
            local w = wanted(r, c)
            if w == "two" then
                for rr = 1, R do for cc = 2, C do
                    local x = grid[rr][cc]
                    if x and x.r == 2 then return moveInto(r, c, rr, cc) end
                end end
                return status("No 2 left to move here")
            elseif w then
                local fr, fc = find(w)
                if fr then return moveInto(r, c, fr, fc) end
            end
            return status("Nothing can go in that gap")
        end
        -- a card: move it to the gap that wants it
        if card.r == 2 then
            if c == 1 then return status("That 2 is already at the start of its row") end
            for rr = 1, R do if not grid[rr][1] then return moveInto(rr, 1, r, c) end end
            return status("A 2 can only go into a gap at the start of a row")
        end
        for rr = 1, R do for cc = 2, C do
            if not grid[rr][cc] then
                local w = wanted(rr, cc)
                if w and w ~= "two" and w.r == card.r and w.s == card.s then return moveInto(rr, cc, r, c) end
            end
        end end
        status(string.format("No gap after the %s", ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[card.r - 1] .. K.SUITS[card.s]))
    end
    local function redeal()
        if over then return end
        if deals >= 3 then return status("No redeals left: three deals per game") end
        push()
        -- keep each row's run from the left; shuffle the rest back with a gap after each run
        local loose = {}
        local fixed = {}
        for r = 1, R do
            fixed[r] = fixedLen(r)
            for c = fixed[r] + 1, C do if grid[r][c] then loose[#loose + 1] = grid[r][c] end end
        end
        K.shuffle(loose)
        -- one gap straight after each row's run, the shuffled cards fill the rest
        local k = 0
        for r = 1, R do
            for c = fixed[r] + 1, C do
                if c == fixed[r] + 1 then grid[r][c] = false
                else k = k + 1; grid[r][c] = loose[k] end
            end
        end
        deals = deals + 1
        flash = nil
        checkOver(); save(); status(); G.redraw(true)
    end

    local saved = st:readSetting("game")
    if type(saved) == "table" and type(saved.grid) == "table" and #saved.grid == R then
        local ok = pcall(function()
            restore(saved)
            for r = 1, R do for c = 1, C do if grid[r][c] == nil then grid[r][c] = false end end end
        end)
        if ok then hist, over = {}, false else deal() end
    else deal() end
    G = K.game{ title = "Gaps", color = K.rgb(0x6A, 0x3D, 0x8F), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() deal(); save(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); over, flash = false, nil
            save(); status(); G.redraw()
          end },
          { text = "Redeal", callback = redeal },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
