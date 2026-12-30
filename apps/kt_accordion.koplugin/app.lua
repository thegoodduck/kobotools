-- Accordion: Squeeze 52 cards into one pile: move a card onto its neighbour or three to the left when suit or rank match
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("accordion")
    local best = st:readSetting("best", 52)
    if type(best) ~= "number" or best < 1 or best > 52 then best = 52 end -- a damaged record reads as none
    local piles, sel, G
    local function setup()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        piles = d
        sel = nil
    end
    local function canMove(i, j) if j ~= i - 1 and j ~= i - 3 then return false end local a, b = piles[i], piles[j]; return a and b and (a.r == b.r or a.s == b.s) end
    local function anyMove() for i = 2, #piles do if canMove(i, i - 1) or (i > 3 and canMove(i, i - 3)) then return true end end return false end
    local function status()
        G.set(#piles == 1 and "One pile — you win!" or string.format("%d piles left   best %d%s", #piles, best, anyMove() and "" or "   (no moves left)"))
    end
    local PER = 8
    -- cards a little shorter when needed so all 7 rows of the full deal fit on the board (the last row,
    -- cards 49-52, used to fall off the bottom)
    local function geo(w, h) local cw = math.floor(w / PER) - 6; return cw, math.min(math.floor(cw * 1.3), math.floor((h - 6) / 7) - 8) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw, ch = geo(w, h)
        for i, c in ipairs(piles) do
            local cx, cy = x + ((i - 1) % PER) * (cw + 6) + 3, y + math.floor((i - 1) / PER) * (ch + 8) + 6
            if cy + ch > y + h then break end
            local target = sel and (canMove(sel, i))
            K.card(bb, cx, cy, cw, ch, c.r, c.s, true, sel == i or target)
            if target then K.ring(bb, cx + cw / 2, cy + ch / 2, cw * 0.35, K.C.green, 5) end
        end
    end
    local function tap(tx, ty)
        local cw, ch = geo(G.bw, G.bh)
        local i = math.floor(ty / (ch + 8)) * PER + math.floor(tx / (cw + 6)) + 1
        if not piles[i] then return end
        if sel and canMove(sel, i) then
            piles[i] = piles[sel]
            table.remove(piles, sel)
            sel = nil
            if #piles < best then best = #piles; st:saveSetting("best", best); st:flush() end
        else sel = (sel == i) and nil or i end
        status(); G.redraw(#piles == 1)
    end
    setup()
    local U = K.undo(function() return { piles = piles } end, 300, function(t) piles, sel = t.piles, nil end)
    G = K.game{ keep = { app = "accordion",
        get = function() if #piles <= 1 then return nil end return { piles = piles } end,
        set = function(t)
            -- a damaged saved deal (not 2..52 real cards) is dropped for a new one
            if type(t.piles) ~= "table" or #t.piles < 2 or #t.piles > 52 then return false end
            for _, c in ipairs(t.piles) do
                if type(c) ~= "table" or type(c.r) ~= "number" or type(c.s) ~= "number" or not K.SUITS[c.s] or c.r % 1 ~= 0 or c.r < 1 or c.r > 13 then return false end
            end
            piles, sel = t.piles, nil
        end },
        title = "Accordion", color = K.C.felt, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New deal", callback = function() U.reset(); setup(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Accordion", "All 52 cards are laid out in a row (read left to right, top to bottom). Tap a card, then tap the card directly before it or three before it: if they share a suit or rank, the selected card moves on top of it. Possible targets get a green ring. Try to end with as few piles as possible — one pile wins.") end } } } }
    status(); G.show()
end
