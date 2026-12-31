-- Calculation: Patience of arithmetic: build four foundations by ones, twos, threes and fours up to King
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("calculation")
    local wins = st:readSetting("wins", 0)
    if type(wins) ~= "number" then wins = 0 end
    -- a damaged saved deal is replaced by a new one instead of stopping the app from opening
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okCard(c) return type(c) == "table" and okn(c.r, 1, 13) and okn(c.s, 1, 4) end
    local function okPile(p, minN)
        if type(p) ~= "table" or #p < (minN or 0) then return false end
        for _, c in ipairs(p) do if not okCard(c) then return false end end
        return true
    end
    local function okSaved(t)
        if type(t.found) ~= "table" or type(t.waste) ~= "table" or not okPile(t.stock) then return false end
        if t.cur ~= nil and not okCard(t.cur) then return false end
        for f = 1, 4 do if not okPile(t.found[f], 1) or not okPile(t.waste[f]) then return false end end
        return true
    end
    local found, waste, stock, cur, sel, G, over
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        found = {}
        -- foundations start with A, 2, 3, 4 (any suits)
        for f = 1, 4 do
            for i, c in ipairs(deck) do if c.r == f then found[f] = { c }; table.remove(deck, i); break end end
        end
        K.shuffle(deck)
        stock, waste, cur, sel, over = deck, { {}, {}, {}, {} }, nil, nil, false
        cur = table.remove(stock)
    end
    local function nextNeed(f) local top = found[f][#found[f]]; if top.r == 13 and #found[f] == 13 then return nil end return (top.r + f - 1) % 13 + 1 end
    local function done() for f = 1, 4 do if #found[f] < 13 then return false end end return true end
    local function status()
        if over then G.set(over) return end
        local needs = {}
        for f = 1, 4 do needs[f] = nextNeed(f) and ({ "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" })[nextNeed(f)] or "✓" end
        G.set("Needs: " .. table.concat(needs, "  ") .. " · stock " .. #stock .. " · wins " .. wins)
    end
    local function geom(w) local cw = math.floor((w - 100) / 5); return cw, math.floor(cw * 1.4) end
    local function paint(bb, x, y, w, h)
        local cw, ch = geom(w)
        K.fill(bb, x, y, w, h, K.rgb(0x1E, 0x6B, 0x3A))
        for f = 1, 4 do
            local fx = x + 20 + (f - 1) * (cw + 20)
            local top = found[f][#found[f]]
            K.card(bb, fx, y + 20, cw, ch, top.r, top.s, true, sel == "f" .. f)
            K.drawText(bb, "+" .. f, 22, fx, y + 24 + ch, cw, 30, K.WHITE, true)
        end
        -- current card
        local cx = x + 20 + 4 * (cw + 20)
        if cur then K.card(bb, cx, y + 20, cw, ch, cur.r, cur.s, true, sel == "cur") else K.rbox(bb, cx, y + 20, cw, ch, nil, K.WHITE, 2, 10) end
        K.drawText(bb, "next", 22, cx, y + 24 + ch, cw, 30, K.WHITE)
        -- waste piles
        local wy = y + ch + 80
        local step = math.max(24, math.min(60, math.floor((h - (wy - y) - ch - 20) / 12)))
        for p = 1, 4 do
            local px = x + 20 + (p - 1) * (cw + 20)
            K.rbox(bb, px, wy, cw, ch, nil, K.rgb(0x9C, 0xD0, 0xA8), 2, 10)
            for k, c in ipairs(waste[p]) do K.card(bb, px, wy + (k - 1) * step, cw, ch, c.r, c.s, true, sel == "w" .. p and k == #waste[p]) end
        end
    end
    local function hit(tx, ty)
        local cw, ch = geom(G.bw)
        local col = math.floor((tx - 20) / (cw + 20)) + 1
        if col < 1 or col > 5 then return nil end
        if ty < 20 + ch + 40 then return col <= 4 and ("f" .. col) or "cur" end
        if col <= 4 then return "w" .. col end
    end
    local function take(src)
        if src == "cur" then return cur end
        local p = tonumber(src:match("^w(%d)"))
        if p then return waste[p][#waste[p]] end
    end
    local function remove(src)
        if src == "cur" then cur = table.remove(stock)
        else local p = tonumber(src:match("^w(%d)")); table.remove(waste[p]) end
    end
    local function tap(tx, ty)
        if over then return end
        local h = hit(tx, ty)
        if not h then return end
        if not sel then
            if h == "cur" or (h:match("^w") and #waste[tonumber(h:sub(2))] > 0) then sel = h end
        else
            local card = take(sel)
            local f = tonumber(h:match("^f(%d)"))
            local p = tonumber(h:match("^w(%d)"))
            if f and card and nextNeed(f) == card.r then found[f][#found[f] + 1] = card; remove(sel)
            elseif p and sel == "cur" then waste[p][#waste[p] + 1] = card; remove(sel) end
            sel = nil
            if done() then over = "All four foundations complete — you win! ★"; wins = wins + 1; st:saveSetting("wins", wins); st:flush()
            elseif not cur and #stock == 0 then
                local any = false
                for q = 1, 4 do local c = waste[q][#waste[q]]; if c then for ff = 1, 4 do if nextNeed(ff) == c.r then any = true end end end end
                if not any then over = "No moves left — new deal?" end
            end
        end
        status(); G.redraw(over ~= false)
    end
    deal()
    local U = K.undo(function() return { found = found, waste = waste, stock = stock, cur = cur, over = over } end, 300, function(t) found, waste, stock, cur, over, sel = t.found, t.waste, t.stock, t.cur, t.over, nil end)
    G = K.game{ keep = { app = "calculation",
        get = function() if over then return nil end return { found = found, waste = waste, stock = stock, cur = cur } end,
        set = function(t) if not okSaved(t) then return false end found, waste, stock, cur, sel, over = t.found, t.waste, t.stock, t.cur, nil, false end },
        title = "Calculation", color = K.C.green, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New deal", callback = function() U.reset(); deal(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Calculation", "Four foundations start with A, 2, 3 and 4. Build on them, regardless of suit:\n\n• Foundation 1 by ones: A 2 3 4 … K\n• Foundation 2 by twos: 2 4 6 8 10 Q A 3 5 7 9 J K\n• Foundation 3 by threes: 3 6 9 Q 2 5 8 J A 4 7 10 K\n• Foundation 4 by fours: 4 8 Q 3 7 J 2 6 10 A 5 9 K\n\nTurn the 'next' card: play it on a foundation, or put it on one of the four waste piles. Only the top card of a waste pile can be played. Tap a card, then where it should go.\n\nPlanning the waste piles is the whole skill. Wins: " .. wins) end } } } }
    status(); G.show()
end
