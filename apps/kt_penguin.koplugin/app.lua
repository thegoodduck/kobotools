-- Penguin: Parlett's patience. The first card dealt is the beak; its three brothers start the foundations,
-- which build up in suit from the beak's rank, round the corner from K to A. Columns build down in suit (A then K),
-- whole suit runs move together, seven flipper cells hold single cards, an empty column takes only the rank below the beak.
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("penguin")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local cols, cells, found, beak, sel, hist, moves, over, G
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local function up(r) return r == 13 and 1 or r + 1 end
    local function down(r) return r == 1 and 13 or r - 1 end

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        beak = deck[1]
        cols, cells, found = {}, {}, {}
        for c = 1, 7 do cols[c] = {} end
        local slot = 0
        local function place(card)
            local c = slot % 7 + 1
            table.insert(cols[c], card)
            slot = slot + 1
        end
        place(beak)
        for k = 2, #deck do
            local card = deck[k]
            if card.r == beak.r then found[card.s] = card.r else place(card) end
        end
        sel, hist, moves, over = nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local c = {}
        for i = 1, 7 do c[i] = {} for k, x in ipairs(cols[i]) do c[i][k] = x end end
        local ce = {}
        for i = 1, 7 do ce[i] = cells[i] or false end
        return { cols = c, cells = ce, found = { found[1] or 0, found[2] or 0, found[3] or 0, found[4] or 0 }, beak = beak, moves = moves }
    end
    local function restore(s)
        cols, beak, moves = s.cols, s.beak, s.moves
        cells, found = {}, {}
        for i = 1, 7 do if s.cells[i] then cells[i] = s.cells[i] end end
        for i = 1, 4 do if (s.found[i] or 0) > 0 then found[i] = s.found[i] end end
    end
    local function push() hist[#hist + 1] = snapshot() if #hist > 300 then table.remove(hist, 1) end end
    local function homeCount()
        local n = 0
        for s = 1, 4 do
            if found[s] then
                local r, k = beak.r, 1
                while r ~= found[s] do r = up(r); k = k + 1 end
                n = n + k
            end
        end
        return n
    end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function status(m)
        if m then return G.set(m) end
        if over then return G.set(over) end
        G.set(string.format("Beak %s%s · empty columns take %s · home %d/52 · moves %d",
            RN[beak.r], K.SUITS[beak.s], RN[down(beak.r)], homeCount(), moves))
    end
    local function checkOver()
        if homeCount() == 52 then
            over = string.format("You win! ★ All home in %d moves · won %d of %d", moves, stats.wins + 1, stats.games)
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    -- the run (same suit, each one lower, wrapping) that ends column c's pile, starting at k
    local function runFrom(c, k)
        local col = cols[c]
        for i = k, #col - 1 do
            if col[i + 1].s ~= col[i].s or col[i + 1].r ~= down(col[i].r) then return false end
        end
        return true
    end
    local function canFound(card)
        local f = found[card.s]
        if not f then return card.r == beak.r end
        return card.r == up(f)
    end
    local function canOnto(card, c)
        local col = cols[c]
        local t = col[#col]
        if not t then return card.r == down(beak.r) end
        return t.s == card.s and card.r == down(t.r)
    end

    -- ---------------------------------------------------------------- layout
    local GAP = 8
    local function geom(w, h)
        local cw = math.floor((w - GAP * 8) / 7)
        local ch = math.floor(cw * 1.38)
        local sh = math.floor(cw * 0.72) -- short cards: cells and foundations
        local fy, cy = 6, 6 + sh + 10
        local ty = cy + sh + 18
        return cw, ch, sh, fy, cy, ty
    end
    local function colX(i, cw) return GAP + (i - 1) * (cw + GAP) end
    local function stepOf(c, h, ch, ty)
        local n = #cols[c]
        local step = math.floor(ch * 0.3)
        if n > 1 then step = math.min(step, math.floor((h - ty - ch - 6) / (n - 1))) end
        return step
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x1E, 0x4A, 0x6A))
        if not cols then return end
        local cw, ch, sh, fy, cy, ty = geom(w, h)
        local dim = K.rgb(0x70, 0x98, 0xB8)
        -- foundations (columns 2..5) with the beak rank label
        K.drawText(bb, "from " .. RN[beak.r], 22, x + colX(1, cw), y + fy, cw, sh, K.rgb(0xD0, 0xE4, 0xF0), true)
        for s = 1, 4 do
            local fx = x + colX(s + 1, cw)
            if found[s] then K.card(bb, fx, y + fy, cw, sh, found[s], s, true, sel and sel.kind == "found")
            else
                K.rbox(bb, fx, y + fy, cw, sh, false, dim, 3, 10)
                K.drawText(bb, K.SUITS[s], math.floor(sh * 0.5), fx, y + fy, cw, sh, dim, true)
            end
        end
        -- the flipper: seven cells
        for i = 1, 7 do
            local px = x + colX(i, cw)
            if cells[i] then K.card(bb, px, y + cy, cw, sh, cells[i].r, cells[i].s, true, sel and sel.kind == "cell" and sel.i == i)
            else K.rbox(bb, px, y + cy, cw, sh, false, dim, 2, 10) end
        end
        for c = 1, 7 do
            local px = x + colX(c, cw)
            local step = stepOf(c, h, ch, ty)
            if #cols[c] == 0 then
                K.rbox(bb, px, y + ty, cw, ch, false, dim, 2, 10)
                K.drawText(bb, RN[down(beak.r)], 30, px, y + ty, cw, ch, dim, true)
            end
            for k, card in ipairs(cols[c]) do
                local on = sel and sel.kind == "col" and sel.i == c and k >= sel.k
                K.card(bb, px, y + ty + (k - 1) * step, cw, ch, card.r, card.s, true, on)
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function after() sel = nil; checkOver(); save(); status(); G.redraw(over and true or (moves % 15 == 0)) end
    local function selectedCards()
        if not sel then return nil end
        if sel.kind == "cell" then return { cells[sel.i] } end
        if sel.kind == "col" then
            local t = {}
            for k = sel.k, #cols[sel.i] do t[#t + 1] = cols[sel.i][k] end
            return t
        end
    end
    local function removeSelected()
        if sel.kind == "cell" then cells[sel.i] = nil
        else for _ = sel.k, #cols[sel.i] do table.remove(cols[sel.i]) end end
    end
    local function toFoundation()
        local cs = selectedCards()
        if not cs or #cs ~= 1 or not canFound(cs[1]) then return false end
        push(); removeSelected(); found[cs[1].s] = cs[1].r; moves = moves + 1
        return true
    end
    local function tap(tx, ty)
        if over or not cols then return end
        local cw, ch, sh, fy, cy, tyy = geom(G.bw, G.bh)
        local c = math.floor((tx - GAP / 2) / (cw + GAP)) + 1
        if c < 1 or c > 7 then return end
        if ty < cy - 4 then
            -- foundation row: send the selection home
            if sel and toFoundation() then return after() end
            sel = nil; status(); return G.redraw()
        end
        if ty < tyy - 8 then
            -- a cell
            if sel then
                local cs = selectedCards()
                if sel.kind == "cell" and sel.i == c then
                    if toFoundation() then return after() end
                    sel = nil; status(); return G.redraw()
                end
                if not cells[c] and #cs == 1 then
                    push(); removeSelected(); cells[c] = cs[1]; moves = moves + 1
                    return after()
                end
                sel = nil
            end
            if cells[c] then sel = { kind = "cell", i = c } end
            status(); return G.redraw()
        end
        -- a column
        if sel then
            local cs = selectedCards()
            if sel.kind == "col" and sel.i == c then
                if #cs == 1 and toFoundation() then return after() end
                sel = nil; status(); return G.redraw()
            end
            if canOnto(cs[1], c) then
                push()
                removeSelected()
                for _, card in ipairs(cs) do table.insert(cols[c], card) end
                moves = moves + 1
                return after()
            end
            local msg = (#cols[c] == 0) and ("An empty column takes only a " .. RN[down(beak.r)] .. " (or a run headed by one)")
                or "Build down in the same suit (an A takes a K)"
            sel = nil
            status(msg); return G.redraw()
        end
        local col = cols[c]
        if #col == 0 then return end
        -- which card was tapped: pick the deepest card of a movable run at or above the tap
        local step = stepOf(c, G.bh, ch, tyy)
        local k = math.floor((ty - tyy) / math.max(1, step)) + 1
        if k > #col then k = #col end
        if k < 1 then k = 1 end
        while k < #col and not runFrom(c, k) do k = k + 1 end
        sel = { kind = "col", i = c, k = k }
        status(); G.redraw()
    end
    local function autoHome()
        if over or not cols then return end
        local any, n = true, 0
        while any do
            any = false
            for c = 1, 7 do
                local t = cols[c][#cols[c]]
                if t and canFound(t) then
                    if n == 0 then push() end
                    table.remove(cols[c]); found[t.s] = t.r; any = true; n = n + 1
                end
            end
            for i = 1, 7 do
                local t = cells[i]
                if t and canFound(t) then
                    if n == 0 then push() end
                    cells[i] = nil; found[t.s] = t.r; any = true; n = n + 1
                end
            end
        end
        if n > 0 then moves = moves + n end
        after()
    end

    local saved = st:readSetting("game")
    if type(saved) == "table" and type(saved.cols) == "table" and type(saved.cells) == "table" and type(saved.beak) == "table" then
        local ok = pcall(restore, saved)
        if ok and #cols == 7 then sel, hist, over = nil, {}, false else deal() end
    else deal() end
    G = K.game{ title = "Penguin", color = K.rgb(0x10, 0x30, 0x50), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function()
            K.confirm("Give up this deal and start a new one?", function() deal(); save(); status(); G.redraw(true) end)
          end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); sel, over = nil, false
            save(); status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
