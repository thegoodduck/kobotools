-- Little Farm: Plant, water and harvest crops day by day; sell at market, buy more fields and beat your best season
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.farm = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("farm")
    local best = st:readSetting("best", 0)
    local CROPS = { { "Wheat", 5, 3, 12, K.C.yellow }, { "Carrot", 8, 4, 20, K.C.orange }, { "Corn", 12, 6, 34, K.C.lime }, { "Pumpkin", 20, 9, 70, K.C.orange }, { "Strawberry", 15, 5, 40, K.C.red } }
    local g, G
    local function newSeason() g = { day = 1, coins = 60, fields = 4, plots = {}, seed = 1, weather = "Sunny", log = "Spring begins! Tap an empty field to plant." } for i = 1, 12 do g.plots[i] = {} end end
    local function status() G.set(string.format("Day %d/30 · %s · %d coins · seed: %s (%d)", g.day, g.weather, g.coins, CROPS[g.seed][1], CROPS[g.seed][2])) end
    local function geom(w, h)
        local cw = math.floor((w - 50) / 4)
        local ph = math.floor(math.min(cw * 1.15, (h - 160 - 110) / 3 - 10))
        return cw, ph
    end
    local function paint(bb, x, y, w, h)
        local sky = g.weather == "Rain" and K.rgb(0xA8, 0xB8, 0xC8) or K.rgb(0xC8, 0xE8, 0xFF)
        K.fill(bb, x, y, w, 140, sky)
        if g.weather == "Sunny" then K.circle(bb, x + w - 90, y + 60, 40, K.C.yellow) elseif g.weather == "Rain" then for k = 0, 30 do K.line(bb, x + k * 36, y + 20, x + k * 36 - 10, y + 50, 2, K.C.blue) end end
        K.fill(bb, x, y + 140, w, h - 140, K.rgb(0x8A, 0xC0, 0x60))
        local cols = 4
        local cw, ph = geom(w, h)
        for i = 1, 12 do
            local px, py = x + 10 + ((i - 1) % cols) * (cw + 10), y + 160 + math.floor((i - 1) / cols) * (ph + 10)
            if i > g.fields then
                local nextOne = i == g.fields + 1
                K.rbox(bb, px, py, cw, ph, K.rgb(0x6E, 0xA0, 0x4C), K.rgb(0x50, 0x80, 0x38), 2, 12)
                if nextOne then
                    local cost = 40 + i * 10
                    K.drawText(bb, "For sale", 26, px, py + ph / 2 - 44, cw, 40, K.WHITE, true)
                    K.drawText(bb, cost .. " coins", 26, px, py + ph / 2 + 4, cw, 40, g.coins >= cost and K.C.yellow or K.WHITE, true)
                end
            else
                local p = g.plots[i]
                K.rbox(bb, px, py, cw, ph, p.wet and K.rgb(0x6A, 0x44, 0x28) or K.rgb(0x9A, 0x6A, 0x40), K.rgb(0x50, 0x34, 0x20), 3, 12)
                for k = 1, 3 do K.fill(bb, px + 10, py + k * ph / 4, cw - 20, 3, K.rgb(0x5A, 0x3A, 0x20)) end
                if p.crop then
                    local c = CROPS[p.crop]
                    local grown = math.min(1, p.age / c[3])
                    for k = 0, 5 do
                        local sx, sy = px + 18 + (k % 3) * (cw - 36) / 2, py + 20 + math.floor(k / 3) * (ph * 0.45)
                        K.line(bb, sx, sy + ph * 0.3, sx, sy + ph * 0.3 - ph * 0.25 * grown - 4, 4, K.C.green)
                        if grown >= 1 then K.circle(bb, sx, sy + ph * 0.3 - ph * 0.25 - 6, math.max(6, cw * 0.06), c[5]) end
                    end
                    K.drawText(bb, grown >= 1 and (c[1] .. " ✓") or (c[1] .. " " .. p.age .. "/" .. c[3]), 22, px, py + ph - 30, cw, 26, K.WHITE, true)
                    if grown < 1 and not p.wet and g.weather ~= "Rain" then
                        K.rrect(bb, px + 8, py + 8, cw - 16, 34, K.C.lblue, 10)
                        K.drawText(bb, "needs water" .. ((p.dry or 0) > 0 and (" (" .. p.dry .. "/3)") or ""), 20, px + 8, py + 8, cw - 16, 34, K.C.navy, true)
                    end
                else
                    K.drawText(bb, "tap to plant", 20, px, py + ph / 2 - 15, cw, 30, K.rgb(0xF0, 0xE0, 0xC0), true)
                end
            end
        end
        K.drawWrapped(bb, g.log, 26, x + 20, y + h - 80, w - 40, K.BLACK)
    end
    local function plotAt(tx, ty)
        local cols = 4
        local cw, ph = geom(G.bw, G.bh)
        local c = math.floor((tx - 10) / (cw + 10))
        local r = math.floor((ty - 160) / (ph + 10))
        if c < 0 or c > 3 or r < 0 or r > 2 then return nil end
        return r * cols + c + 1
    end
    local function tap(tx, ty)
        if g.day > 30 then return end
        local i = plotAt(tx, ty)
        if not i then return end
        if i > g.fields then
            local cost = 40 + i * 10
            if i ~= g.fields + 1 then g.log = "Buy fields in order." elseif g.coins >= cost then g.coins = g.coins - cost; g.fields = i; g.log = "Bought a new field for " .. cost .. "." else g.log = "Not enough coins for that field." end
        else
            local p = g.plots[i]
            if not p.crop then
                local c = CROPS[g.seed]
                if g.coins >= c[2] then g.coins = g.coins - c[2]; p.crop, p.age = g.seed, 0; g.log = "Planted " .. c[1] .. "." else g.log = "Not enough coins for seeds." end
            elseif p.age >= CROPS[p.crop][3] then
                local c = CROPS[p.crop]
                local price = c[4] + math.random(-3, 3)
                g.coins = g.coins + price; g.log = "Harvested " .. c[1] .. " and sold it for " .. price .. "."
                g.plots[i] = {}
            elseif not p.wet then p.wet = true; g.log = "Watered the " .. CROPS[p.crop][1] .. "."
            else g.log = "Already watered today." end
        end
        status(); G.redraw()
    end
    local function nextDay()
        if g.day > 30 then return end
        for i = 1, g.fields do
            local p = g.plots[i]
            if p.crop then
                if p.wet or g.weather == "Rain" then p.age = p.age + 1; p.dry = 0 else p.dry = (p.dry or 0) + 1; if p.dry >= 3 then g.log = "A " .. CROPS[p.crop][1] .. " withered from thirst!"; g.plots[i] = {} end end
                if g.plots[i].crop then g.plots[i].wet = nil end
            end
        end
        g.day = g.day + 1
        local r = math.random()
        g.weather = r < 0.25 and "Rain" or (r < 0.85 and "Sunny" or "Cloudy")
        if g.weather == "Rain" then g.log = "Rain today — crops are watered for free." end
        if g.day > 30 then
            local total = g.coins
            if total > best then best = total; st:saveSetting("best", best); st:flush() end
            g.log = "The season is over! You finished with " .. total .. " coins (best " .. best .. "). Tap Restart for a new season."
        end
        status(); G.redraw(true)
    end
    newSeason()
    G = K.game{ keep = { app = "farm",
        get = function() if g.day > 30 then return nil end return g end,
        set = function(t) if type(t.plots) ~= "table" or #t.plots ~= 12 or type(t.day) ~= "number" or not CROPS[t.seed] then return false end g = t end },
        title = "Little Farm", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Seed…", callback = function() local o = {} for i, c in ipairs(CROPS) do o[i] = string.format("%s — seed %d, %d days, sells ~%d", c[1], c[2], c[3], c[4]) end K.choose("Seed to plant", o, function(i) g.seed = i; status() end) end },
          { text = "Water all", callback = function()
              if g.day > 30 then return end
              local n = 0
              for i = 1, g.fields do local p = g.plots[i]; if p.crop and not p.wet and p.age < CROPS[p.crop][3] then p.wet = true; n = n + 1 end end
              g.log = n > 0 and ("Watered " .. n .. (n == 1 and " field." or " fields.")) or "Nothing needs water."
              status(); G.redraw() end },
          { text = "Next day", callback = nextDay },
          { text = "Restart", callback = function() newSeason(); status(); G.redraw(true) end },
          { text = "Help", callback = function() K.viewer("Little Farm", "You have 30 days. Tap an empty field to plant the chosen seed, tap a growing crop to water it, and tap a ripe crop (✓) to harvest and sell it.\n\nCrops only grow on days they are watered (rain waters everything). Three dry days and a crop withers.\n\nBuy more fields with your profits. Finish the season with as many coins as you can. Best: " .. best) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_farm", is_doc_only = false }
