-- Monte Carlo: Quick patience: remove touching pairs of the same rank from a 5×5 grid, then close the gaps
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.montecarlo = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("montecarlo")
    local best = st:readSetting("best", 52)
    local grid, stock, sel, G, over
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        grid = {}
        for i = 1, 25 do grid[i] = table.remove(deck) end
        stock, sel, over = deck, nil, false
    end
    local function left() local n = #stock for i = 1, 25 do if grid[i] then n = n + 1 end end return n end
    local function adjacent(a, b)
        local ra, ca = math.floor((a - 1) / 5), (a - 1) % 5
        local rb, cb = math.floor((b - 1) / 5), (b - 1) % 5
        return a ~= b and math.abs(ra - rb) <= 1 and math.abs(ca - cb) <= 1
    end
    local function anyPair() for a = 1, 25 do for b = a + 1, 25 do if grid[a] and grid[b] and grid[a].r == grid[b].r and adjacent(a, b) then return true end end end return false end
    local function consolidate()
        local cards = {}
        for i = 1, 25 do if grid[i] then cards[#cards + 1] = grid[i] end end
        while #cards < 25 and #stock > 0 do cards[#cards + 1] = table.remove(stock) end
        grid = {}
        for i = 1, 25 do grid[i] = cards[i] end
    end
    local function status()
        if over then G.set(over) return end
        G.set(string.format("Cards left %d · best %d%s", left(), best, anyPair() and "" or " · no pairs: tap Close gaps"))
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x5A, 0x40))
        local cw = math.floor((w - 60) / 5)
        local ch = math.floor(math.min(cw * 1.4, (h - 40) / 5))
        for i = 1, 25 do
            local c = grid[i]
            local px, py = x + 10 + ((i - 1) % 5) * (cw + 10), y + 10 + math.floor((i - 1) / 5) * (ch + 6)
            if c then K.card(bb, px, py, cw, ch - 6, c.r, c.s, true, sel == i)
            else K.rbox(bb, px, py, cw, ch - 6, nil, K.rgb(0x60, 0x90, 0x70), 2, 10) end
        end
    end
    local function tap(tx, ty)
        if over then return end
        local cw = math.floor((G.bw - 60) / 5)
        local ch = math.floor(math.min(cw * 1.4, (G.bh - 40) / 5))
        local c, r = math.floor((tx - 10) / (cw + 10)), math.floor((ty - 10) / (ch + 6))
        if c < 0 or c > 4 or r < 0 or r > 4 then return end
        local i = r * 5 + c + 1
        if not grid[i] then return end
        if sel and sel ~= i and grid[sel].r == grid[i].r and adjacent(sel, i) then
            grid[sel], grid[i] = nil, nil; sel = nil
            if left() == 0 then over = "Cleared the whole deck! ★"; best = 0; st:saveSetting("best", 0); st:flush() end
        else sel = (sel == i) and nil or i end
        status(); G.redraw(over ~= false)
    end
    deal()
    local U = K.undo(function() return { grid = grid, stock = stock, over = over } end, 300, function(t) grid, stock, over, sel = t.grid, t.stock, t.over, nil end)
    G = K.game{ keep = { app = "montecarlo",
        get = function() if over then return nil end return { grid = grid, stock = stock } end,
        set = function(t) if type(t.grid) ~= "table" or type(t.stock) ~= "table" then return false end grid, stock, sel, over = t.grid, t.stock, nil, nil end },
        title = "Monte Carlo", color = K.C.green, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Close gaps", callback = U.wrap(function()
              if anyPair() then K.info("There are still touching pairs to remove.") return end
              local before = left()
              consolidate()
              if not anyPair() then over = "No more pairs — " .. before .. " cards left."; if before < best then best = before; st:saveSetting("best", best); st:flush() end end
              status(); G.redraw(true)
          end) },
          { text = "New deal", callback = function() U.reset(); deal(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Monte Carlo", "Remove pairs of cards of the same rank that touch each other — side by side, above/below, or diagonally. Tap one card, then its partner.\n\nWhen no pairs touch, press Close gaps: the remaining cards slide up in order and new cards fill the grid from the stock.\n\nWin by clearing all 52 cards. Best result: " .. best .. " cards left.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_montecarlo", is_doc_only = false }
