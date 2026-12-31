-- Block Puzzle: Place coloured pieces on a 10x10 board and clear rows and columns
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("blocks")
    local best = st:readSetting("best", 0)
    if type(best) ~= "number" or best < 0 then best = 0 end -- a damaged record reads as none
    local N = 10
    local PIECES = {
        { { 0, 0 } }, { { 0, 0 }, { 0, 1 } }, { { 0, 0 }, { 1, 0 } }, { { 0, 0 }, { 0, 1 }, { 0, 2 } }, { { 0, 0 }, { 1, 0 }, { 2, 0 } },
        { { 0, 0 }, { 0, 1 }, { 0, 2 }, { 0, 3 } }, { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 } }, { { 0, 0 }, { 0, 1 }, { 1, 0 }, { 1, 1 } },
        { { 0, 0 }, { 0, 1 }, { 0, 2 }, { 1, 0 }, { 1, 1 }, { 1, 2 }, { 2, 0 }, { 2, 1 }, { 2, 2 } }, { { 0, 0 }, { 1, 0 }, { 1, 1 } },
        { { 0, 1 }, { 1, 0 }, { 1, 1 } }, { { 0, 0 }, { 0, 1 }, { 1, 1 } }, { { 0, 0 }, { 0, 1 }, { 1, 0 } },
        { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 2, 1 }, { 2, 2 } }, { { 0, 0 }, { 0, 1 }, { 0, 2 }, { 0, 3 }, { 0, 4 } }, { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 } },
    }
    local g, hand, sel, score, over, G
    local function newHand() hand = {} for i = 1, 3 do local p = math.random(#PIECES) hand[i] = { p = p, col = math.random(9) } end end
    local function fits(p, r, c)
        for _, cell in ipairs(PIECES[p]) do
            local rr, cc = r + cell[1], c + cell[2]
            if rr < 1 or rr > N or cc < 1 or cc > N or g[rr][cc] > 0 then return false end
        end
        return true
    end
    local function anyFits()
        for _, h in ipairs(hand) do if h then for r = 1, N do for c = 1, N do if fits(h.p, r, c) then return true end end end end end
        return false
    end
    local function setup()
        g = {} for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = 0 end end
        score, sel, over = 0, nil, false
        newHand()
    end
    local function status() G.set(over and ("No room! Final score " .. score .. "  (best " .. best .. ")") or ("Score " .. score .. "   Best " .. best .. (sel and "   – tap the board" or "   – pick a piece"))) end
    local function paint(bb, x, y, w, h)
        local bh = h - 230
        local gr = K.grid(w, bh, N, N)
        for r = 1, N do for c = 1, N do
            local cx, cy = gr.xy(r, c)
            if g[r][c] > 0 then K.box(bb, x + cx + 1, y + cy + 1, gr.cell - 2, gr.cell - 2, K.SEQ[g[r][c]], K.BLACK, 2)
            else K.box(bb, x + cx + 1, y + cy + 1, gr.cell - 2, gr.cell - 2, K.GRAY_E, K.GRAY, 1) end
        end end
        local slot = math.floor(w / 3)
        for i, hd in ipairs(hand) do
            local sx, sy = x + (i - 1) * slot, y + bh + 10
            if sel == i then K.rbox(bb, sx + 4, sy, slot - 8, 215, K.C.lyellow, K.C.orange, 5, 16) end
            if hd then
                -- each piece as big as its slot allows (up to 60 px cells), centred in the slot
                local pw, ph = 1, 1
                for _, cell in ipairs(PIECES[hd.p]) do pw = math.max(pw, cell[2] + 1); ph = math.max(ph, cell[1] + 1) end
                local cs = math.floor(math.min(60, (slot - 40) / pw, 195 / ph))
                local ox, oy = sx + math.floor((slot - pw * cs) / 2), sy + math.floor((215 - ph * cs) / 2)
                for _, cell in ipairs(PIECES[hd.p]) do K.box(bb, ox + cell[2] * cs, oy + cell[1] * cs, cs - 2, cs - 2, K.SEQ[hd.col], K.BLACK, 2) end
            end
        end
    end
    -- Undo the last few placements (board, pieces in hand, score); picking a piece isn't a move
    local U = K.undo(function() return { g = g, hand = hand, score = score, over = over } end, 3,
        function(t) g, hand, score, over, sel = t.g, t.hand, t.score, t.over, nil end)
    local tap
    tap = U.wrap(function(tx, ty)
        if over then return end
        local bh = G.bh - 230
        if ty > bh then
            local i = math.floor(tx / (G.bw / 3)) + 1
            if hand[i] then sel = i end
        elseif sel then
            local gr = K.grid(G.bw, bh, N, N)
            local r, c = gr.hit(tx, ty)
            if r then
                -- the tap is the piece's centre; fall back to its top-left corner (the old rule)
                local pw, ph = 1, 1
                for _, cell in ipairs(PIECES[hand[sel].p]) do pw = math.max(pw, cell[2] + 1); ph = math.max(ph, cell[1] + 1) end
                local r2, c2 = r - math.floor((ph - 1) / 2), c - math.floor((pw - 1) / 2)
                if fits(hand[sel].p, r2, c2) then r, c = r2, c2 end
            end
            if r and fits(hand[sel].p, r, c) then
                for _, cell in ipairs(PIECES[hand[sel].p]) do g[r + cell[1]][c + cell[2]] = hand[sel].col end
                score = score + #PIECES[hand[sel].p]
                hand[sel] = false
                sel = nil
                local rows, cols = {}, {}
                for i = 1, N do
                    local fr, fc = true, true
                    for j = 1, N do if g[i][j] == 0 then fr = false end if g[j][i] == 0 then fc = false end end
                    if fr then rows[#rows + 1] = i end
                    if fc then cols[#cols + 1] = i end
                end
                for _, i in ipairs(rows) do for j = 1, N do g[i][j] = 0 end end
                for _, i in ipairs(cols) do for j = 1, N do g[j][i] = 0 end end
                local lines = #rows + #cols
                score = score + lines * lines * 10
                if not hand[1] and not hand[2] and not hand[3] then newHand() end
                if not anyFits() then over = true end
                if score > best then best = score; st:saveSetting("best", best); st:flush() end
            end
        end
        status(); G.redraw()
    end)
    setup()
    G = K.game{ keep = { app = "blocks",
        get = function() if over then return nil end return { g = g, hand = hand, score = score } end,
        set = function(t)
            -- a damaged saved game (bad cells, pieces or score) is dropped for a new one
            local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
            if type(t.g) ~= "table" or #t.g ~= N or type(t.hand) ~= "table" then return false end
            if t.score ~= nil and not okn(t.score, 0, math.huge) then return false end
            for r = 1, N do
                if type(t.g[r]) ~= "table" then return false end
                for c = 1, N do if not okn(t.g[r][c], 0, #K.SEQ) then return false end end
            end
            local any = false
            for i = 1, 3 do
                local h = t.hand[i]
                if h ~= false then
                    if type(h) ~= "table" or not okn(h.p, 1, #PIECES) or not okn(h.col, 1, #K.SEQ) then return false end
                    any = true
                end
            end
            if not any then return false end
            g, hand, score, sel, over = t.g, t.hand, t.score or 0, nil, false
        end },
        title = "Block Puzzle", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "↶ Undo", callback = function()
              if U.pop() then status() else G.set("Nothing to undo (up to 3 moves back).") end
              G.redraw() end },
          { text = "New game", callback = function() setup(); U.reset(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
