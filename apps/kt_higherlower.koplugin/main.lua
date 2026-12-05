-- Higher or Lower: Guess whether the next card is higher or lower; build a streak and cash out before it breaks
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.higherlower = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("higherlower")
    local best = st:readSetting("best", 0)
    local deck, cur, prev, streak, G, msg, hist
    local function newDeck() deck = {} for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end K.shuffle(deck) end
    local function start() newDeck(); cur = table.remove(deck); prev = nil; hist = {}; streak = 0; msg = "Will the next card be higher or lower?" end
    local function guess(hi)
        if #deck == 0 then newDeck() end
        local nx = table.remove(deck)
        prev = cur
        table.insert(hist, 1, cur); if #hist > 8 then table.remove(hist) end
        if (hi and nx.r > cur.r) or (not hi and nx.r < cur.r) then streak = streak + 1; msg = "Right! Streak " .. streak
            if streak > best then best = streak; st:saveSetting("best", best); st:flush() end
        elseif nx.r == cur.r then msg = "Same rank — a free pass!"
        else msg = streak > 0 and ("Wrong — streak ended at " .. streak .. ".") or "Wrong — try again!"; streak = 0 end
        cur = nx
        G.set(msg .. " · best " .. best); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x1E, 0x6B, 0x3A))
        if prev then K.card(bb, x + w / 2 - 330, y + 140, 220, 320, prev.r, prev.s, true, false) end
        K.card(bb, x + w / 2 - 90, y + 100, 280, 400, cur.r, cur.s, true, true)
        K.drawText(bb, msg, 34, x, y + 20, w, 60, msg:find("^Wrong") and K.C.lred or K.WHITE, true)
        K.drawText(bb, "Streak " .. streak .. "   ·   best " .. best, 52, x, y + 530, w, 80, K.C.yellow, true)
        -- odds for the next card, counted from what's left in the deck
        local hi, lo = 0, 0
        for _, c in ipairs(deck) do if c.r > cur.r then hi = hi + 1 elseif c.r < cur.r then lo = lo + 1 end end
        local n = math.max(1, #deck)
        local cw = math.floor((w - 80) / 2)
        for i, v in ipairs({ { "▲ higher", hi }, { "▼ lower", lo } }) do
            local bx = x + 30 + (i - 1) * (cw + 20)
            local pct = math.floor(v[2] * 100 / n + 0.5)
            K.rbox(bb, bx, y + 630, cw, 110, K.rgb(0x14, 0x4E, 0x2A), K.WHITE, 2, 18)
            K.fill(bb, bx + 12, y + 712, math.floor((cw - 24) * pct / 100), 14, pct >= 50 and K.C.lime or K.C.orange)
            K.drawText(bb, v[1] .. "  " .. pct .. "%", 38, bx, y + 636, cw, 70, K.WHITE, true)
        end
        K.drawText(bb, #deck .. " cards left in the deck", 28, x, y + 760, w, 50, K.LIGHT)
        if #hist > 0 then
            K.drawText(bb, "Played so far", 26, x, y + 830, w, 40, K.LIGHT, true)
            local cw2, gap = 100, 14
            local n2 = math.min(#hist, math.floor((w - 40) / (cw2 + gap)))
            local sx = x + math.floor((w - n2 * (cw2 + gap) + gap) / 2)
            for i = 1, n2 do K.card(bb, sx + (i - 1) * (cw2 + gap), y + 880, cw2, 145, hist[i].r, hist[i].s, true, false) end
        end
    end
    start()
    G = K.game{ title = "Higher or Lower", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Higher ▲", callback = function() guess(true) end }, { text = "Lower ▼", callback = function() guess(false) end }, { text = "New deck", callback = function() start(); G.set(msg); G.redraw(true) end } } } }
    G.set(msg .. " · best " .. best); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_higherlower", is_doc_only = false }
