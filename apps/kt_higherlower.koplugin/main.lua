-- Higher or Lower: Guess whether the next card is higher or lower; build a streak and cash out before it breaks
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.higherlower = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("higherlower")
    local best = st:readSetting("best", 0)
    local deck, cur, prev, streak, G, msg
    local function newDeck() deck = {} for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end K.shuffle(deck) end
    local function start() newDeck(); cur = table.remove(deck); prev = nil; streak = 0; msg = "Will the next card be higher or lower?" end
    local function guess(hi)
        if #deck == 0 then newDeck() end
        local nx = table.remove(deck)
        prev = cur
        if (hi and nx.r > cur.r) or (not hi and nx.r < cur.r) then streak = streak + 1; msg = "Right! Streak " .. streak
            if streak > best then best = streak; st:saveSetting("best", best); st:flush() end
        elseif nx.r == cur.r then msg = "Same rank — a free pass!"
        else msg = "Wrong — streak ended at " .. streak .. "."; streak = 0 end
        cur = nx
        G.set(msg .. " · best " .. best); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x1E, 0x6B, 0x3A))
        if prev then K.card(bb, x + w / 2 - 330, y + 140, 220, 320, prev.r, prev.s, true, false) end
        K.card(bb, x + w / 2 - 90, y + 100, 280, 400, cur.r, cur.s, true, true)
        K.drawText(bb, "Streak " .. streak, 60, x, y + 560, w, 80, K.C.yellow, true)
        local p = 0
        for _, c in ipairs(deck) do if c.r > cur.r then p = p + 1 end end
        K.drawText(bb, string.format("Chance next is higher: %d%%", #deck > 0 and math.floor(p * 100 / #deck) or 50), 26, x, y + 650, w, 40, K.WHITE)
    end
    start()
    G = K.game{ title = "Higher or Lower", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Higher ▲", callback = function() guess(true) end }, { text = "Lower ▼", callback = function() guess(false) end }, { text = "New deck", callback = function() start(); G.set(msg); G.redraw(true) end } } } }
    G.set(msg .. " · best " .. best); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_higherlower", is_doc_only = false }
