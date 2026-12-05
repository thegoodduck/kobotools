-- Clock Patience: The classic luck patience: cards dealt round a clock face; turn them up and see if the Kings come last
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.clocksol = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("clocksol")
    local played, won = st:readSetting("played", 0), st:readSetting("won", 0)
    local piles, faceup, cur, curPile, G, over
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        piles, faceup = {}, {}
        for p = 1, 13 do piles[p], faceup[p] = {}, {} end
        for i, c in ipairs(deck) do table.insert(piles[(i - 1) % 13 + 1], c) end
        curPile, cur, over = 13, nil, false
    end
    local function step()
        if over then return end
        if not cur then cur = table.remove(piles[curPile]) return end
        local p = cur.r
        table.insert(faceup[p], cur)
        if #faceup[13] == 4 then
            local all = true
            for q = 1, 12 do if #faceup[q] < 4 then all = false end end
            played = played + 1
            if all then won = won + 1; over = "Every card turned — you win! ★" else over = "The fourth King came up too soon. Game over." end
            st:saveSetting("played", played); st:saveSetting("won", won); st:flush()
            cur = nil
            return
        end
        curPile = p
        cur = table.remove(piles[p])
        if not cur then over = "Stuck — no cards left in that pile." end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x5A, 0x24, 0x2A))
        local cx, cy = x + w / 2, y + h * 0.46
        local R = math.min(w, h) * 0.36
        local cw, ch = 96, 134
        for p = 1, 13 do
            local px, py
            if p == 13 then px, py = cx, cy else local a = math.rad(p * 30 - 90); px, py = cx + math.cos(a) * R, cy + math.sin(a) * R end
            if #piles[p] > 0 then K.card(bb, px - cw / 2 - 6, py - ch / 2 - 6, cw, ch, 1, 1, false) end
            local f = faceup[p][#faceup[p]]
            if f then K.card(bb, px - cw / 2, py - ch / 2, cw, ch, f.r, f.s, true, false)
            elseif #piles[p] == 0 then K.rbox(bb, px - cw / 2, py - ch / 2, cw, ch, nil, K.rgb(0xA0, 0x60, 0x60), 2, 10) end
            K.drawText(bb, (#faceup[p] > 0 and (#faceup[p] .. "/4") or ""), 18, px - 40, py + ch / 2 + 2, 80, 24, K.WHITE)
            if p == curPile and not over then K.ring(bb, px, py, ch * 0.62, K.C.yellow, 4) end
        end
        if cur then K.card(bb, x + 30, y + h - ch - 40, cw * 1.3, ch * 1.3, cur.r, cur.s, true, true); K.drawTextL(bb, "goes to " .. ({ "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11 (J)", "12 (Q)", "centre (K)" })[cur.r], 26, x + 50 + cw * 1.3, y + h - ch, K.WHITE, true) end
    end
    local function status() G.set(over or string.format("Tap to turn the next card · won %d of %d", won, played)) end
    deal()
    G = K.game{ keep = { app = "clocksol",
        get = function() if over then return nil end return { p = piles, f = faceup, c = cur, cp = curPile } end,
        set = function(t) if type(t.p) ~= "table" or #t.p ~= 13 or type(t.f) ~= "table" or #t.f ~= 13 or type(t.cp) ~= "number" then return false end for i = 1, 13 do t.p[i] = t.p[i] or {} t.f[i] = t.f[i] or {} end piles, faceup, cur, curPile, over = t.p, t.f, t.c, t.cp, false end },
        title = "Clock Patience", color = K.C.red, paint = paint, on_close = on_close, tap = function() step(); status(); G.redraw(over ~= false) end, rows = {
        { { text = "Turn", callback = function() step(); status(); G.redraw(over ~= false) end },
          { text = "Auto-play", callback = function() local n = 0 while not over and n < 200 do step(); n = n + 1 end status(); G.redraw(true) end },
          { text = "New deal", callback = function() deal(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Clock Patience", "Thirteen piles of four cards are dealt: one for each hour of a clock (Jack = 11, Queen = 12) and one in the centre for the Kings.\n\nStart with the centre pile. Turn its top card and place it face up beside the pile matching its rank, then turn the top card of that pile, and so on.\n\nYou win if all cards are turned before the fourth King appears. It's pure luck — about 1 game in 13 comes out.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_clocksol", is_doc_only = false }
