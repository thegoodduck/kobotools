-- Beleaguered Castle: eight rows, build down regardless of suit, one card at a time; aces start home
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("castle")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local variant = st:readSetting("variant", 1) -- 1 Beleaguered Castle, 2 Streets and Alleys
    local VNAMES = { "Beleaguered Castle", "Streets and Alleys" }
    local NR = 8
    local rows, found, sel, hist, moves, over, G

    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        found = { 0, 0, 0, 0 }
        if variant == 1 then
            local rest = {}
            for _, c in ipairs(deck) do if c.r == 1 then found[c.s] = 1 else rest[#rest + 1] = c end end
            deck = rest
        end
        rows = {}
        for i = 1, NR do rows[i] = {} end
        local i = 0
        for _, c in ipairs(deck) do i = i % NR + 1; table.insert(rows[i], c) end
        sel, hist, moves, over = nil, {}, 0, false
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function snapshot()
        local c = {}
        for i = 1, NR do c[i] = {} for k, x in ipairs(rows[i]) do c[i][k] = x end end
        return { rows = c, found = { found[1], found[2], found[3], found[4] }, moves = moves, variant = variant }
    end
    local function restore(s) rows, found, moves = s.rows, s.found, s.moves end
    local function push() hist[#hist + 1] = snapshot() if #hist > 400 then table.remove(hist, 1) end end
    local function home() return found[1] + found[2] + found[3] + found[4] end
    local function save() st:saveSetting("game", not over and snapshot() or nil); st:flush() end
    local function checkOver()
        if home() == 52 then
            over = "You win! ★ All 52 cards home in " .. moves .. " moves"
            stats.wins = stats.wins + 1
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function anyMove()
        local empty = false
        for i = 1, NR do if #rows[i] == 0 then empty = true end end
        for i = 1, NR do
            local c = rows[i][#rows[i]]
            if c then
                if found[c.s] == c.r - 1 then return true end
                if empty and #rows[i] > 1 then return true end
                for j = 1, NR do
                    local d = rows[j][#rows[j]]
                    if j ~= i and d and d.r == c.r + 1 then return true end
                end
            end
        end
        return false
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then return G.set(over) end
        G.set(string.format("%sHome %d/52 · moves %d · won %d of %d%s", variant == 2 and "Streets & Alleys · " or "", home(), moves, stats.wins, stats.games,
            anyMove() and "" or " · no moves left"))
    end

    -- ---------------------------------------------------------------- layout: foundations on top, eight rows across
    local FW, FH = 120, 168
    local function geom(w, h)
        local ty = 10 + FH + 20
        local rh = math.floor((h - ty - 4) / NR)
        local ch = rh - 10
        local cw = math.floor(ch * 0.72)
        return cw, ch, rh, ty
    end
    local function stepOf(i, w)
        local cw = geom(w, G.bh)
        local n = #rows[i]
        local step = 96
        if n > 1 then step = math.min(step, math.floor((w - 20 - cw) / (n - 1))) end
        return step
    end
    local function foundX(s, w) return math.floor((w - 4 * FW - 3 * 30) / 2) + (s - 1) * (FW + 30) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x3A, 0x4A, 0x6A))
        local cw, ch, rh, ty = geom(w, h)
        for s = 1, 4 do
            local fx = x + foundX(s, w)
            if found[s] > 0 then K.card(bb, fx, y + 10, FW, FH, found[s], s, true)
            else
                K.rbox(bb, fx, y + 10, FW, FH, false, K.rgb(0x9A, 0xAA, 0xCA), 3, 10)
                K.drawText(bb, K.SUITS[s], 60, fx, y + 10, FW, FH, K.rgb(0x9A, 0xAA, 0xCA), true)
            end
        end
        for i = 1, NR do
            local ry = y + ty + (i - 1) * rh
            local step = stepOf(i, w)
            if #rows[i] == 0 then K.rbox(bb, x + 10, ry, cw, ch, false, K.rgb(0x7A, 0x8A, 0xAA), 2, 8) end
            for k, c in ipairs(rows[i]) do
                K.card(bb, x + 10 + (k - 1) * step, ry, cw, ch, c.r, c.s, true, sel == i and k == #rows[i])
            end
        end
    end

    -- ---------------------------------------------------------------- moves
    local function toFound(i)
        local c = rows[i][#rows[i]]
        if c and found[c.s] == c.r - 1 then
            push()
            table.remove(rows[i])
            found[c.s] = c.r
            moves = moves + 1
            return true
        end
    end
    local function after() sel = nil; checkOver(); save(); status(); G.redraw(over and true) end
    local function rowAt(ty)
        local _, _, rh, ty0 = geom(G.bw, G.bh)
        local i = math.floor((ty - ty0) / rh) + 1
        if i >= 1 and i <= NR then return i end
    end
    local function tap(tx, ty)
        if over then return end
        local _, _, _, ty0 = geom(G.bw, G.bh)
        if ty < ty0 - 8 then
            if sel and toFound(sel) then return after() end
            sel = nil; status(); return G.redraw()
        end
        local i = rowAt(ty)
        if not i then return end
        if sel then
            if sel == i then
                -- a second tap on the same row sends the card home if it can go
                if toFound(i) then return after() end
                sel = nil; status(); return G.redraw()
            end
            local c = rows[sel][#rows[sel]]
            local d = rows[i][#rows[i]]
            if not d or d.r == c.r + 1 then
                push()
                table.remove(rows[sel])
                table.insert(rows[i], c)
                moves = moves + 1
                return after()
            end
            sel = nil
            if #rows[i] > 0 then sel = i end
            local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
            status(RN[c.r] .. K.SUITS[c.s] .. " can't go on " .. RN[d.r] .. K.SUITS[d.s] .. ": build down by one, any suit")
            return G.redraw()
        end
        if #rows[i] > 0 then sel = i end
        status(); G.redraw()
    end
    -- send home every card that can go; a card is safe to send when no row card could still need it
    local function autoHome()
        if over then return end
        local any = true
        while any do
            any = false
            for i = 1, NR do if toFound(i) then any = true end end
        end
        after()
    end

    local saved = st:readSetting("game")
    if type(saved) == "table" and type(saved.rows) == "table" and type(saved.found) == "table" and saved.variant == variant then
        local ok = pcall(restore, saved)
        if ok and #rows == NR then sel, hist, over = nil, {}, false else deal() end
    else deal() end
    G = K.game{ title = VNAMES[1], color = K.rgb(0x2A, 0x3A, 0x6A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New…", callback = function()
              K.choose("New game", { "Beleaguered Castle (aces start home)", "Streets and Alleys (aces dealt too)", "Statistics" }, function(v)
                  if v == 3 then return K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end
                  variant = v; st:saveSetting("variant", v)
                  deal(); save(); status(); G.redraw(true)
              end)
          end },
          { text = "Undo", callback = function()
            local s = table.remove(hist)
            if not s then return end
            restore(s); sel, over = nil, false
            save(); status(); G.redraw()
          end },
          { text = "Home ▲", callback = autoHome } } } }
    status(); G.show()
end
