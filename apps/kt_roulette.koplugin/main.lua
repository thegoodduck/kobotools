-- Roulette: European roulette with a colour wheel, chips and red/black, odd/even, dozens and number bets
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.roulette = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("roulette")
    local chips = st:readSetting("chips", 1000)
    local REDS = { [1] = true, [3] = true, [5] = true, [7] = true, [9] = true, [12] = true, [14] = true, [16] = true, [18] = true, [19] = true, [21] = true, [23] = true, [25] = true, [27] = true, [30] = true, [32] = true, [34] = true, [36] = true }
    local WHEEL = { 0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26 }
    local bets, stake, last, msg, history, G = {}, 10, nil, "Tap the table to place chips, then spin", {}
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
        if #bets == 0 then msg = "Tap the table to place a bet first"; G.redraw(); return end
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
    local cells = {}      -- betting-table cells, board-relative, rebuilt on each paint
    local lastBets = {}
    local TH = 310        -- betting table height
    local function key(kind, v) return kind .. ":" .. tostring(v) end
    local function paint(bb, x, y, w, h)
        local avail = h - TH - 170
        local R = math.floor(math.min(w, avail) / 2) - 10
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
        local yy = cy + R + 14
        K.drawText(bb, string.format("Chips %d   ·   stake %d   ·   on table %d", chips, stake, placed()), 30, x, yy, w, 44, K.BLACK, true)
        K.drawText(bb, msg or "", 28, x, yy + 44, w, 40, K.C.navy, true)
        for i, hnum in ipairs(history) do
            if 40 + (i - 1) * 64 + 30 > w then break end
            K.disc(bb, x + 40 + (i - 1) * 64, yy + 112, 24, colOf(hnum), K.BLACK, 2); K.drawText(bb, hnum, 22, x + 16 + (i - 1) * 64, yy + 88, 48, 48, K.WHITE, true)
        end
        -- the betting table: 0, three rows of twelve numbers, dozens, outside bets
        cells = {}
        local function cell(cx0, cy0, cw, ch, fill, label, kind, v, tc)
            K.box(bb, x + cx0, y + cy0, cw, ch, fill, K.C.wood, 2)
            K.drawText(bb, label, 26, x + cx0, y + cy0, cw, ch, tc or K.WHITE, true)
            cells[#cells + 1] = { cx0, cy0, cw, ch, kind, v, label }
        end
        local tx, ty = 20, h - TH
        local zw = 70
        local nw = math.floor((w - 40 - zw) / 12)
        local nh = 62
        local felt = K.rgb(0x1E, 0x6B, 0x3A)
        cell(tx, ty, zw, nh * 3, K.C.green, "0", "num", 0)
        for c = 1, 12 do for r = 1, 3 do
            local num = 3 * c - (r - 1)
            cell(tx + zw + (c - 1) * nw, ty + (r - 1) * nh, nw, nh, colOf(num), tostring(num), "num", num)
        end end
        local dy = ty + nh * 3
        for d = 1, 3 do cell(tx + zw + (d - 1) * nw * 4, dy, nw * 4, 56, felt, ({ "1st 12", "2nd 12", "3rd 12" })[d], "dozen", d) end
        local oy = dy + 56
        local OUT = { { "1-18", "low" }, { "Even", "even" }, { "Red", "red" }, { "Black", "black" }, { "Odd", "odd" }, { "19-36", "high" } }
        for i, o in ipairs(OUT) do
            local f = o[2] == "red" and K.C.red or (o[2] == "black" and K.BLACK or felt)
            cell(tx + zw + (i - 1) * nw * 2, oy, nw * 2, 56, f, o[1], o[2], nil)
        end
        -- chips on the table
        local tot = {}
        for _, bt in ipairs(bets) do local k = key(bt.kind, bt.v); tot[k] = (tot[k] or 0) + bt.amt end
        for _, c in ipairs(cells) do
            local amt = tot[key(c[5], c[6])]
            if amt then
                local ccx, ccy = x + c[1] + c[3] / 2, y + c[2] + c[4] / 2
                K.disc(bb, ccx, ccy, 25, K.C.yellow, K.BLACK, 3)
                K.drawText(bb, tostring(amt), amt >= 100 and 18 or 22, ccx - 25, ccy - 25, 50, 50, K.BLACK, true)
            end
        end
    end
    local function tap(px, py)
        for _, c in ipairs(cells) do
            if px >= c[1] and px < c[1] + c[3] and py >= c[2] and py < c[2] + c[4] then
                local label = c[5] == "dozen" and c[7] or c[7]
                bet(c[5], c[6], label); return
            end
        end
    end
    local spin0 = spin
    spin = function() if #bets > 0 then lastBets = {} for i, bt in ipairs(bets) do lastBets[i] = bt end end spin0() end
    G = K.game{ title = "Roulette", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Stake: " .. stake, callback = function() K.choose("Chip value", { "5", "10", "25", "50", "100" }, function(_, t)
              stake = tonumber(t); K.setBtn(G.buttons[1][1], "Stake: " .. stake); G.redraw() end) end },
          { text = "Clear bets", callback = function() chips = chips + placed(); bets = {}; msg = "Bets taken back"; save(); G.redraw() end },
          { text = "Rebet", callback = function()
              if #lastBets == 0 then msg = "No previous bets yet"; G.redraw(); return end
              local need = 0 for _, bt in ipairs(lastBets) do need = need + bt.amt end
              if need > chips then msg = "Not enough chips to repeat"; G.redraw(); return end
              for _, bt in ipairs(lastBets) do chips = chips - bt.amt; bets[#bets + 1] = { kind = bt.kind, v = bt.v, amt = bt.amt, label = bt.label } end
              msg = "Same bets again (on table " .. placed() .. ")"; save(); G.redraw() end },
          { text = "SPIN", bg = K.C.lgreen, callback = function() spin() end } } } }
    G.set("Just for fun — no real money"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_roulette", is_doc_only = false }
