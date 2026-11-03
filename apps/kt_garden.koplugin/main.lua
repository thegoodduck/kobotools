-- Garden Planner: When to sow, plant out and harvest each crop, as a colour month calendar
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.garden = function(on_close)
    local K = require("ktkit")
    local st = K.settings("garden")
    local CROPS = st:readSetting("crops") or {
        { name = "Tomatoes", sow = { 2, 4 }, plant = { 5, 6 }, harvest = { 7, 10 } }, { name = "Lettuce", sow = { 3, 8 }, plant = { 4, 9 }, harvest = { 5, 10 } },
        { name = "Carrots", sow = { 3, 7 }, plant = nil, harvest = { 6, 11 } }, { name = "Potatoes", sow = nil, plant = { 3, 5 }, harvest = { 6, 9 } },
        { name = "Beans", sow = { 4, 6 }, plant = { 5, 7 }, harvest = { 7, 10 } }, { name = "Courgette", sow = { 4, 5 }, plant = { 5, 6 }, harvest = { 7, 9 } },
        { name = "Peas", sow = { 3, 6 }, plant = nil, harvest = { 6, 8 } }, { name = "Onions", sow = { 2, 3 }, plant = { 3, 4 }, harvest = { 7, 9 } },
        { name = "Strawberries", sow = nil, plant = { 4, 9 }, harvest = { 6, 8 } }, { name = "Garlic", sow = nil, plant = { 10, 11 }, harvest = { 6, 7 } } }
    local shift = st:readSetting("shift", 0) -- months to shift for climate
    local G
    local function inRange(rng, m) if not rng then return false end local a, b = (rng[1] + shift - 1) % 12 + 1, (rng[2] + shift - 1) % 12 + 1; if a <= b then return m >= a and m <= b end return m >= a or m <= b end
    local function paint(bb, x, y, w, h)
        local lw = 230
        local mw = (w - lw) / 12
        local rh = math.min(80, math.floor((h - 120) / #CROPS))
        local now = tonumber(os.date("%m"))
        for m = 1, 12 do
            K.drawText(bb, ("JFMAMJJASOND"):sub(m, m), 24, x + lw + (m - 1) * mw, y, mw, 36, m == now and K.C.red or K.DARK, m == now)
        end
        K.fill(bb, x + lw + (now - 1) * mw, y + 36, mw, #CROPS * rh, K.C.lyellow)
        for i, c in ipairs(CROPS) do
            local yy = y + 40 + (i - 1) * rh
            K.drawTextL(bb, c.name, 26, x, yy + rh / 2 - 16, K.BLACK, true)
            for m = 1, 12 do
                local mx = x + lw + (m - 1) * mw
                local third = math.floor((rh - 10) / 3)
                if inRange(c.sow, m) then K.fill(bb, mx + 1, yy + 4, mw - 2, third, K.C.brown) end
                if inRange(c.plant, m) then K.fill(bb, mx + 1, yy + 4 + third, mw - 2, third, K.C.green) end
                if inRange(c.harvest, m) then K.fill(bb, mx + 1, yy + 4 + 2 * third, mw - 2, third, K.C.orange) end
            end
            K.fill(bb, x, yy + rh - 1, w, 1, K.LIGHT)
        end
        local ly = y + 50 + #CROPS * rh
        K.fill(bb, x, ly, 30, 24, K.C.brown); K.drawTextL(bb, "sow", 22, x + 40, ly, K.BLACK)
        K.fill(bb, x + 140, ly, 30, 24, K.C.green); K.drawTextL(bb, "plant out", 22, x + 180, ly, K.BLACK)
        K.fill(bb, x + 340, ly, 30, 24, K.C.orange); K.drawTextL(bb, "harvest", 22, x + 380, ly, K.BLACK)
    end
    G = K.game{ title = "Garden Planner", color = K.C.green, paint = paint, on_close = on_close,
        tap = function(_, ty)
            local rh = math.min(80, math.floor((G.bh - 120) / #CROPS))
            local c = CROPS[math.floor((ty - 40) / rh) + 1]
            if not c then return end
            local now = tonumber(os.date("%m"))
            local t = {}
            if inRange(c.sow, now) then t[#t + 1] = "Sow now" end
            if inRange(c.plant, now) then t[#t + 1] = "Plant out now" end
            if inRange(c.harvest, now) then t[#t + 1] = "Harvest now" end
            G.set(c.name .. ": " .. (#t > 0 and table.concat(t, ", ") or "nothing to do this month"))
        end,
        rows = { { { text = "Earlier ◀", callback = function() shift = shift - 1; st:saveSetting("shift", shift); st:flush(); G.set("Shifted " .. shift .. " month(s) for your climate"); G.redraw() end },
            { text = "Later ▶", callback = function() shift = shift + 1; st:saveSetting("shift", shift); st:flush(); G.set("Shifted " .. shift .. " month(s) for your climate"); G.redraw() end },
            { text = "Southern hem.", callback = function() shift = (shift == 6) and 0 or 6; st:saveSetting("shift", shift); st:flush(); G.set(shift == 6 and "Southern hemisphere (+6 months)" or "Northern hemisphere"); G.redraw() end } } } }
    G.set("Tap a crop for this month's jobs (temperate northern climate)"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_garden", is_doc_only = false }
