-- Star Trader: Buy low, sell high across six star systems: fuel, pirates, booms and busts. Beat your best fortune
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    K.seed()
    local st = K.settings("startrader")
    local PLANETS = {
        { "Sol", K.C.blue }, { "Vega", K.C.purple }, { "Altair", K.C.orange }, { "Rigel", K.C.cyan }, { "Draco", K.C.red }, { "Lyra", K.C.green },
    }
    -- base price per planet for each good: Food, Ore, Tech, Medicine, Luxuries
    local GOODS = { "Food", "Ore", "Tech", "Medicine", "Luxuries" }
    local BASE = {
        { 10, 60, 180, 90, 300 }, { 25, 30, 220, 140, 260 }, { 18, 75, 120, 60, 380 },
        { 30, 45, 260, 70, 240 }, { 40, 20, 300, 160, 200 }, { 8, 90, 200, 110, 420 },
    }
    local POS = { { 0, 0 }, { 3, 2 }, { -2, 3 }, { 4, -2 }, { -3, -3 }, { 1, 5 } }
    local g, G
    local function newGame()
        g = { day = 1, maxDay = 40, credits = 500, fuel = 20, tank = 20, hold = 20, at = 1, cargo = { 0, 0, 0, 0, 0 }, prices = {}, log = "Welcome, trader. You have 40 days.", event = {} }
        for p = 1, #PLANETS do g.prices[p] = {} end
    end
    local function reprice()
        for p = 1, #PLANETS do for i = 1, #GOODS do
            local f = 0.75 + math.random() * 0.5
            if g.event[p] and g.event[p].good == i then f = f * g.event[p].mul end
            g.prices[p][i] = math.max(1, math.floor(BASE[p][i] * f))
        end end
    end
    local function used() local n = 0 for _, v in ipairs(g.cargo) do n = n + v end return n end
    local function dist(a, b) local dx, dy = POS[a][1] - POS[b][1], POS[a][2] - POS[b][2]; return math.max(1, math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)) end
    local function worth() local w = g.credits for i, v in ipairs(g.cargo) do w = w + v * g.prices[g.at][i] end return w end
    local function finish()
        local w = worth()
        local best = st:readSetting("best", 0)
        local msg = string.format("Day %d: your voyage is over.\nFinal fortune: %d credits.", g.maxDay, w)
        if w > best then st:saveSetting("best", w); st:flush(); msg = msg .. "\n\n★ New best fortune! ★" else msg = msg .. "\nBest: " .. best end
        K.viewer("Star Trader", msg)
        newGame(); reprice()
    end
    local function status() G.set(string.format("Day %d/%d · %d cr · fuel %d/%d · hold %d/%d · best %d", g.day, g.maxDay, g.credits, g.fuel, g.tank, used(), g.hold, st:readSetting("best", 0))) end
    local function travel(to)
        local d = dist(g.at, to)
        if d > g.fuel then K.info("Not enough fuel: " .. d .. " needed.") return end
        g.fuel = g.fuel - d; g.day = g.day + d; g.at = to
        g.event = {}
        local roll = math.random()
        g.log = "Arrived at " .. PLANETS[to][1] .. " after " .. d .. " days."
        if roll < 0.12 then
            local lost = math.floor(g.credits * 0.15)
            local i = math.random(#GOODS)
            local cl = math.floor(g.cargo[i] / 2)
            g.credits = g.credits - lost; g.cargo[i] = g.cargo[i] - cl
            g.log = g.log .. " Pirates! They took " .. lost .. " credits" .. (cl > 0 and (" and " .. cl .. " " .. GOODS[i]) or "") .. "."
        elseif roll < 0.3 then
            local i = math.random(#GOODS)
            local boom = math.random() < 0.5
            g.event[to] = { good = i, mul = boom and 2.2 or 0.4 }
            g.log = g.log .. (boom and " Shortage of " .. GOODS[i] .. " here — prices soar!" or " Glut of " .. GOODS[i] .. " here — dirt cheap!")
        elseif roll < 0.38 then
            g.credits = g.credits + 100
            g.log = g.log .. " You salvaged a drifting pod worth 100 credits."
        end
        reprice()
        if g.day >= g.maxDay then G.redraw(); finish() end
        status(); G.redraw(true)
    end
    local function paint(bb, x, y, w, h)
        -- star map
        local mh = math.floor(h * 0.4)
        K.fill(bb, x, y, w, mh, K.rgb(0x10, 0x14, 0x30))
        for i = 1, 60 do local sx, sy = (i * 7919) % w, (i * 104729) % mh; K.fill(bb, x + sx, y + sy, 3, 3, K.WHITE) end
        local function pxy(p) return x + w / 2 + POS[p][1] * w / 11, y + mh / 2 - POS[p][2] * mh / 12 end
        local ax, ay = pxy(g.at)
        for p = 1, #PLANETS do
            local px, py = pxy(p)
            if p ~= g.at then
                local d = dist(g.at, p)
                K.line(bb, ax, ay, px, py, 2, d <= g.fuel and K.GRAY or K.DARK)
            end
        end
        for p = 1, #PLANETS do
            local px, py = pxy(p)
            K.circle(bb, px, py, p == g.at and 30 or 20, PLANETS[p][2])
            if p == g.at then K.ring(bb, px, py, 40, K.C.yellow, 5) end
            local lbl = PLANETS[p][1] .. (p ~= g.at and (" (" .. dist(g.at, p) .. ")") or "")
            K.drawTextL(bb, lbl, 24, px + 34, py - 16, K.WHITE, true)
        end
        -- market table
        local ty = y + mh + 16
        K.drawTextL(bb, "Market at " .. PLANETS[g.at][1], 32, x + 20, ty, PLANETS[g.at][2], true)
        ty = ty + 48
        local rh = math.floor((h - mh - 170) / (#GOODS + 1))
        K.drawTextL(bb, "Good", 24, x + 20, ty, K.DARK, true)
        K.drawTextL(bb, "Price", 24, x + 280, ty, K.DARK, true)
        K.drawTextL(bb, "vs normal", 24, x + 440, ty, K.DARK, true)
        K.drawTextL(bb, "In hold", 24, x + w - 160, ty, K.DARK, true)
        for i = 1, #GOODS do
            local yy = ty + i * rh
            local pr, base = g.prices[g.at][i], BASE[g.at][i]
            local ratio = pr / base
            if i % 2 == 0 then K.fill(bb, x + 10, yy - 6, w - 20, rh, K.rgb(0xF2, 0xF2, 0xF8)) end
            K.drawTextL(bb, GOODS[i], 28, x + 20, yy, K.BLACK, true)
            K.drawTextL(bb, tostring(pr), 28, x + 280, yy, K.BLACK)
            local bw = math.floor(math.min(2.4, ratio) / 2.4 * 260)
            K.rrect(bb, x + 440, yy + 6, bw, rh - 24, ratio < 0.9 and K.C.green or (ratio > 1.15 and K.C.red or K.C.yellow), 6)
            K.drawTextL(bb, tostring(g.cargo[i]), 28, x + w - 160, yy, K.C.navy, true)
        end
        K.drawWrapped(bb, g.log, 24, x + 20, y + h - 96, w - 40, K.DARK)
    end
    local function pickGood(title, cb) K.choose(title, (function() local o = {} for i, n in ipairs(GOODS) do o[i] = n .. " — " .. g.prices[g.at][i] .. " cr (have " .. g.cargo[i] .. ")" end return o end)(), cb) end
    newGame(); reprice()
    G = K.game{ keep = { app = "startrader",
        get = function() if g.day >= g.maxDay then return nil end return g end,
        set = function(t) if type(t.cargo) ~= "table" or type(t.prices) ~= "table" or not t.prices[t.at] or type(t.day) ~= "number" then return false end g = t end },
        title = "Star Trader", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Buy", callback = function() pickGood("Buy which good?", function(i)
              local maxN = math.min(g.hold - used(), math.floor(g.credits / g.prices[g.at][i]))
              if maxN <= 0 then K.info("No room or not enough credits.") return end
              K.input("Buy " .. GOODS[i] .. " (max " .. maxN .. ")", "", function(t) local n = math.min(maxN, typed(t, "How many", true) or 0); if n > 0 then g.credits = g.credits - n * g.prices[g.at][i]; g.cargo[i] = g.cargo[i] + n; g.log = "Bought " .. n .. " " .. GOODS[i] .. "." end status(); G.redraw() end, tostring(maxN), true)
          end) end },
          { text = "Sell", callback = function() pickGood("Sell which good?", function(i)
              if g.cargo[i] == 0 then K.info("You have no " .. GOODS[i] .. ".") return end
              K.input("Sell " .. GOODS[i] .. " (have " .. g.cargo[i] .. ")", "", function(t) local n = math.min(g.cargo[i], typed(t, "How many", true) or 0); if n > 0 then g.credits = g.credits + n * g.prices[g.at][i]; g.cargo[i] = g.cargo[i] - n; g.log = "Sold " .. n .. " " .. GOODS[i] .. " for " .. n * g.prices[g.at][i] .. " cr." end status(); G.redraw() end, tostring(g.cargo[i]), true)
          end) end },
          { text = "Travel", callback = function()
              local o, idx = {}, {}
              for p = 1, #PLANETS do if p ~= g.at then o[#o + 1] = PLANETS[p][1] .. " — " .. dist(g.at, p) .. " days / fuel"; idx[#idx + 1] = p end end
              K.choose("Travel to", o, function(i) travel(idx[i]) end)
          end } },
        { { text = "Refuel", callback = function()
              local need = g.tank - g.fuel
              local cost = 12
              local n = math.min(need, math.floor(g.credits / cost))
              if n <= 0 then K.info(need == 0 and "Tank is full." or "Not enough credits.") return end
              g.fuel = g.fuel + n; g.credits = g.credits - n * cost; g.log = "Bought " .. n .. " fuel for " .. n * cost .. " cr."
              status(); G.redraw()
          end },
          { text = "Upgrade", callback = function()
              K.choose("Shipyard", { "Bigger hold +10 (800 cr)", "Bigger tank +10 (600 cr)" }, function(i)
                  local cost = i == 1 and 800 or 600
                  if g.credits < cost then K.info("Not enough credits.") return end
                  g.credits = g.credits - cost
                  if i == 1 then g.hold = g.hold + 10 else g.tank = g.tank + 10 end
                  g.log = i == 1 and "Hold expanded." or "Fuel tank expanded."
                  status(); G.redraw()
              end)
          end },
          { text = "Help", callback = function() K.viewer("Star Trader", "You have 40 days to make your fortune.\n\nBuy goods where they are cheap (green bars) and sell where they are expensive (red bars). Travel costs one fuel and one day per light-year shown on the map. Refuel costs 12 credits per unit.\n\nWatch for shortages and gluts announced when you arrive, and beware of pirates. Upgrade your hold and tank at the shipyard.\n\nYour final fortune counts credits plus cargo at local prices.") end } } } }
    status(); G.show()
end
