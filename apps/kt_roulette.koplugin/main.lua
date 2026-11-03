-- Roulette: European roulette with a colour wheel, chips and red/black, odd/even, dozens and number bets
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.roulette = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("roulette")
    local chips = st:readSetting("chips", 1000)
    local REDS = { [1] = true, [3] = true, [5] = true, [7] = true, [9] = true, [12] = true, [14] = true, [16] = true, [18] = true, [19] = true, [21] = true, [23] = true, [25] = true, [27] = true, [30] = true, [32] = true, [34] = true, [36] = true }
    local WHEEL = { 0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26 }
    local bets, stake, last, msg, history, G = {}, 10, nil, "Place bets, then spin", {}
    local function colOf(n) return n == 0 and K.C.green or (REDS[n] and K.C.red or K.BLACK) end
    local function save() st:saveSetting("chips", chips); st:flush() end
    local function placed() local s = 0 for _, b in ipairs(bets) do s = s + b.amt end return s end
    local function wins(b, n)
        if b.kind == "num" then return b.v == n and 36 or 0 end
        if n == 0 then return 0 end
        if b.kind == "red" then return REDS[n] and 2 or 0 elseif b.kind == "black" then return (not REDS[n]) and 2 or 0
        elseif b.kind == "odd" then return n % 2 == 1 and 2 or 0 elseif b.kind == "even" then return n % 2 == 0 and 2 or 0
        elseif b.kind == "low" then return n <= 18 and 2 or 0 elseif b.kind == "high" then return n >= 19 and 2 or 0
        elseif b.kind == "dozen" then return math.ceil(n / 12) == b.v and 3 or 0 end
        return 0
    end
    local function spin()
        if #bets == 0 then msg = "Place a bet first"; G.redraw(); return end
        local n = WHEEL[math.random(#WHEEL)]
        last = n
        local won = 0
        for _, b in ipairs(bets) do won = won + b.amt * wins(b, n) end
        chips = chips + won
        msg = string.format("%d %s — you %s", n, n == 0 and "green" or (REDS[n] and "red" or "black"), won > 0 and ("win " .. won .. "!") or "lose")
        table.insert(history, 1, n)
        while #history > 12 do table.remove(history) end
        bets = {}
        if chips <= 0 then chips = 1000; msg = msg .. " · broke! 1000 new chips" end
        save(); G.redraw(true)
    end
    local function bet(kind, v, label)
        if chips < stake then msg = "Not enough chips"; G.redraw(); return end
        chips = chips - stake
        bets[#bets + 1] = { kind = kind, v = v, amt = stake, label = label }
        msg = string.format("Bet %d on %s (on table %d)", stake, label, placed())
        save(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local R = math.floor(math.min(w, h * 0.5) / 2) - 10
        local cx, cy = x + w / 2, y + R + 10
        local n = #WHEEL
        for i, num in ipairs(WHEEL) do
            local a0, a1 = (i - 1) / n * 2 * math.pi - math.pi / 2, i / n * 2 * math.pi - math.pi / 2
            K.poly(bb, { cx + R * 0.55 * math.cos(a0), cy + R * 0.55 * math.sin(a0), cx + R * math.cos(a0), cy + R * math.sin(a0), cx + R * math.cos(a1), cy + R * math.sin(a1), cx + R * 0.55 * math.cos(a1), cy + R * 0.55 * math.sin(a1) }, colOf(num))
            local am = (a0 + a1) / 2
            K.drawText(bb, num, 18, cx + R * 0.8 * math.cos(am) - 20, cy + R * 0.8 * math.sin(am) - 14, 40, 28, K.WHITE, true)
            if last == num then K.circle(bb, cx + R * 0.62 * math.cos(am), cy + R * 0.62 * math.sin(am), 12, K.WHITE) end
        end
        K.circle(bb, cx, cy, R * 0.5, K.C.wood)
        K.drawText(bb, last and tostring(last) or "?", 70, cx - R * 0.4, cy - R * 0.4, R * 0.8, R * 0.8, last and colOf(last) or K.BLACK, true)
        local yy = cy + R + 20
        K.drawText(bb, string.format("Chips %d   ·   stake %d   ·   on table %d", chips, stake, placed()), 30, x, yy, w, 44, K.BLACK, true)
        K.drawText(bb, msg or "", 28, x, yy + 46, w, 40, K.C.navy, true)
        for i, hnum in ipairs(history) do K.disc(bb, x + 40 + (i - 1) * 80, yy + 130, 30, colOf(hnum), K.BLACK, 2); K.drawText(bb, hnum, 24, x + 10 + (i - 1) * 80, yy + 100, 60, 60, K.WHITE, true) end
    end
    G = K.game{ title = "Roulette", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Red", bg = K.C.lred, callback = function() bet("red", nil, "red") end }, { text = "Black", callback = function() bet("black", nil, "black") end },
          { text = "Odd", callback = function() bet("odd", nil, "odd") end }, { text = "Even", callback = function() bet("even", nil, "even") end },
          { text = "1-18", callback = function() bet("low", nil, "1-18") end }, { text = "19-36", callback = function() bet("high", nil, "19-36") end } },
        { { text = "Dozen…", callback = function() K.choose("Dozen", { "1-12", "13-24", "25-36" }, function(i, t) bet("dozen", i, t) end) end },
          { text = "Number…", callback = function() K.input("Number 0-36 (pays 35:1)", "", function(t) local v = tonumber(t); if v and v >= 0 and v <= 36 then bet("num", math.floor(v), tostring(math.floor(v))) end end, "", true) end },
          { text = "Stake", callback = function() K.choose("Chip value", { "5", "10", "25", "50", "100" }, function(_, t) stake = tonumber(t); G.redraw() end) end },
          { text = "SPIN", bg = K.C.lgreen, callback = spin } } } }
    G.set("Just for fun — no real money"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_roulette", is_doc_only = false }
