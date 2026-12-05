-- Aces Up: Quick solitaire: discard lower cards of the same suit until only aces remain
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.acesup = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("acesup")
    local stats = st:readSetting("stats", { played = 0, won = 0 })
    local cols, stock, sel, G
    local function rankV(r) return r == 1 and 14 or r end
    local function setup()
        stock = {}
        for s = 1, 4 do for r = 1, 13 do stock[#stock + 1] = { r = r, s = s } end end
        K.shuffle(stock)
        cols = { {}, {}, {}, {} }
        for i = 1, 4 do cols[i][1] = table.remove(stock) end
        sel = nil
        stats.played = stats.played + 1; st:saveSetting("stats", stats); st:flush()
    end
    local function left() local n = 0 for i = 1, 4 do n = n + #cols[i] end return n end
    local function won() if #stock > 0 then return false end for i = 1, 4 do if #cols[i] ~= 1 or cols[i][1].r ~= 1 then return false end end return true end
    local function canDiscard(i)
        local c = cols[i][#cols[i]]
        if not c then return false end
        for j = 1, 4 do local t = cols[j][#cols[j]]; if j ~= i and t and t.s == c.s and rankV(t.r) > rankV(c.r) then return true end end
        return false
    end
    local function status() G.set(won() and "You won! Only aces left" or string.format("Stock %d   Cards on table %d   Won %d/%d", #stock, left(), stats.won, stats.played)) end
    local function geo(w) local cw = math.floor(w / 4) - 20; return cw, math.floor(cw * 1.4), math.floor(cw * 0.32) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw, ch, step = geo(w)
        for i = 1, 4 do
            for k, c in ipairs(cols[i]) do
                local top = k == #cols[i]
                K.card(bb, x + 10 + (i - 1) * (cw + 20), y + 20 + (k - 1) * step, cw, ch, c.r, c.s, true, top and sel == i)
                if top and canDiscard(i) then K.ring(bb, x + 10 + (i - 1) * (cw + 20) + cw - 24, y + 20 + (k - 1) * step + ch - 24, 14, K.C.red, 5) end
            end
            if #cols[i] == 0 then K.rbox(bb, x + 10 + (i - 1) * (cw + 20), y + 20, cw, ch, false, K.WHITE, 3, 14) end
        end
        if #stock > 0 then K.card(bb, x + math.floor((w - cw) / 2), y + h - ch - 20, cw, ch, 1, 1, false) end
    end
    local function tap(tx, ty)
        local cw, ch, step = geo(G.bw)
        if ty > G.bh - ch - 20 and #stock > 0 then
            for i = 1, 4 do if #stock > 0 then cols[i][#cols[i] + 1] = table.remove(stock) end end
            sel = nil; status(); G.redraw(); return
        end
        local i = math.floor((tx - 10) / (cw + 20)) + 1
        if i < 1 or i > 4 then return end
        if sel and sel ~= i and #cols[i] == 0 then cols[i][1] = table.remove(cols[sel]); sel = nil
        elseif canDiscard(i) then table.remove(cols[i]); sel = nil
        elseif #cols[i] > 0 then sel = (sel == i) and nil or i end
        if won() then stats.won = stats.won + 1; st:saveSetting("stats", stats); st:flush() end
        status(); G.redraw(won())
    end
    setup()
    local U = K.undo(function() return { cols = cols, stock = stock } end, 300, function(t) cols, stock, sel = t.cols, t.stock, nil end)
    G = K.game{ keep = { app = "acesup",
        get = function() if won() then return nil end return { cols = cols, stock = stock } end,
        set = function(t) if type(t.cols) ~= "table" or #t.cols ~= 4 or type(t.stock) ~= "table" then return false end cols, stock, sel = t.cols, t.stock, nil; stats.played = math.max(stats.won, stats.played - 1); st:saveSetting("stats", stats); st:flush() end },
        title = "Aces Up", color = K.C.felt, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New deal", callback = function() U.reset(); setup(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Aces Up", "Tap a top card to discard it when another column's top card has the same suit and a higher rank (aces high; red ring = discardable). Tap a top card, then an empty column, to move it there. Tap the stock to deal one card onto each column. Win by leaving only the four aces.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_acesup", is_doc_only = false }
