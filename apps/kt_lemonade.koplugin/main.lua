-- Lemonade Stand: Run a lemonade stand for 30 days: weather, prices, stock and profit
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lemonade = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("lemonade")
    local best = st:readSetting("best", 0)
    local s, G
    local WEATHER = { { "Sunny ☀", 1.0, K.C.yellow }, { "Hot & dry", 1.5, K.C.orange }, { "Cloudy ☁", 0.7, K.GRAY }, { "Rainy ☂", 0.35, K.C.blue }, { "Storm ⚡", 0.1, K.C.navy } }
    local function newGame()
        s = { day = 1, cash = 20.0, lemons = 0, sugar = 0, cups = 0, price = 0.5, recipe = 1, log = {}, weather = math.random(1, 3), rep = 1.0 }
    end
    local function costs() return { lemons = 0.4, sugar = 0.15, cups = 0.05 } end
    local function status() G.set(string.format("Day %d/30   Cash $%.2f   %s", s.day, s.cash, WEATHER[s.weather][1])) end
    local function buy(item, n)
        local c = costs()[item] * n
        if c > s.cash then K.info("Not enough cash") return end
        s.cash = s.cash - c
        s[item] = s[item] + n
        status(); G.redraw()
    end
    local function simulate()
        local w = WEATHER[s.weather]
        local demand = math.floor((60 + math.random(0, 40)) * w[2] * s.rep * math.max(0.05, (1.6 - s.price) ^ 2) * (0.7 + 0.3 * s.recipe))
        local canMake = math.min(s.cups, math.floor(s.lemons / (0.25 * s.recipe)), math.floor(s.sugar / (0.2 * s.recipe)))
        local sold = math.min(demand, canMake)
        s.cups = s.cups - sold
        s.lemons = s.lemons - math.ceil(sold * 0.25 * s.recipe)
        s.sugar = s.sugar - math.ceil(sold * 0.2 * s.recipe)
        local income = sold * s.price
        s.cash = s.cash + income
        local spoiled = math.floor(s.lemons * 0.2)
        s.lemons = s.lemons - spoiled
        if sold < demand then s.rep = math.max(0.5, s.rep - 0.05) else s.rep = math.min(1.6, s.rep + 0.03 * s.recipe) end
        if s.price > 1.2 then s.rep = math.max(0.5, s.rep - 0.04) end
        table.insert(s.log, 1, string.format("Day %d %s: %d wanted, sold %d at $%.2f = $%.2f%s", s.day, w[1], demand, sold, s.price, income, spoiled > 0 and (", " .. spoiled .. " lemons spoiled") or ""))
        s.day = s.day + 1
        s.weather = math.random(1, 100) <= 60 and math.random(1, 2) or math.random(3, 5)
        if s.day > 30 then
            if s.cash > best then best = s.cash; st:saveSetting("best", best); st:flush() end
            K.info(string.format("Season over!\nFinal cash $%.2f\nBest ever $%.2f", s.cash, best), 10)
            newGame()
        end
        status(); G.redraw(true)
    end
    local function paint(bb, x, y, w, h)
        local w2 = WEATHER[s.weather]
        K.rbox(bb, x, y, w, 160, w2[3], K.BLACK, 3, 20)
        K.drawText(bb, "Forecast: " .. w2[1], 48, x, y, w, 160, (s.weather >= 4) and K.WHITE or K.BLACK, true)
        local lines = {
            { "Lemons", s.lemons, K.C.yellow }, { "Sugar (cups)", s.sugar, K.C.lpink }, { "Paper cups", s.cups, K.C.lblue },
            { "Price per cup", string.format("$%.2f", s.price), K.C.lgreen }, { "Recipe strength", ({ "weak", "normal", "strong" })[s.recipe], K.C.lorange },
            { "Reputation", string.format("%d%%", s.rep * 100), K.C.lpurple },
        }
        for i, l in ipairs(lines) do
            local yy = y + 180 + (i - 1) * 74
            K.rbox(bb, x, yy, w, 66, l[3], K.GRAY, 2, 14)
            K.drawTextL(bb, l[1], 34, x + 20, yy + 12, K.BLACK, true)
            K.drawText(bb, tostring(l[2]), 34, x + w - 300, yy, 280, 66, K.BLACK, true)
        end
        local ly = y + 180 + 6 * 74 + 20
        for i = 1, math.min(#s.log, math.floor((h - (ly - y)) / 40)) do K.drawTextL(bb, s.log[i], 22, x + 10, ly + (i - 1) * 40, i == 1 and K.BLACK or K.DARK) end
    end
    newGame()
    G = K.game{ title = "Lemonade Stand", color = K.C.yellow, paint = paint, on_close = on_close, rows = {
        { { text = "+10 lemons $4", bg = K.C.lyellow, callback = function() buy("lemons", 10) end }, { text = "+10 sugar $1.5", callback = function() buy("sugar", 10) end },
          { text = "+25 cups $1.25", callback = function() buy("cups", 25) end } },
        { { text = "Price −", callback = function() s.price = math.max(0.1, s.price - 0.05); G.redraw() end },
          { text = "Price +", callback = function() s.price = math.min(3, s.price + 0.05); G.redraw() end },
          { text = "Recipe", callback = function() s.recipe = s.recipe % 3 + 1; G.redraw() end },
          { text = "Open ▶", bg = K.C.lgreen, callback = simulate } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lemonade", is_doc_only = false }
