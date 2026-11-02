-- Resistor Colours: Colour-band resistor decoder drawn in real colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.resistor = function(on_close)
    local K = require("ktkit")
    local bandc = { { "Black", K.BLACK }, { "Brown", K.C.brown }, { "Red", K.C.red }, { "Orange", K.C.orange }, { "Yellow", K.C.yellow },
        { "Green", K.C.green }, { "Blue", K.C.blue }, { "Violet", K.C.purple }, { "Grey", K.GRAY }, { "White", K.WHITE } }
    local gold, silver = K.rgb(0xC8, 0xA0, 0x20), K.rgb(0xB0, 0xB0, 0xB8)
    local st = K.settings("resistor")
    local b = st:readSetting("bands") or { 2, 3, 3, 1 } -- digit1, digit2, multiplier index (0-based), tolerance 1=gold 2=silver 3=brown
    local sel = 1
    local G
    local tol = { { "Gold ±5%", gold }, { "Silver ±10%", silver }, { "Brown ±1%", K.C.brown }, { "Red ±2%", K.C.red } }
    local function value()
        local v = ((b[1] - 1) * 10 + (b[2] - 1)) * 10 ^ (b[3] - 1)
        local s
        if v >= 1e6 then s = K.fmt(v / 1e6, 2) .. " MΩ" elseif v >= 1e3 then s = K.fmt(v / 1e3, 2) .. " kΩ" else s = K.fmt(v, 2) .. " Ω" end
        return s .. "  " .. tol[b[4]][1]:match("±.*")
    end
    local function upd() st:saveSetting("bands", b); st:flush(); G.set(value()); G.redraw() end
    local function paint(bb, x, y, w, h)
        local ry, rh = y + 40, math.floor(h * 0.28)
        K.fill(bb, x, ry + math.floor(rh / 2) - 6, w, 12, K.GRAY)
        K.rbox(bb, x + math.floor(w * 0.15), ry, math.floor(w * 0.7), rh, K.rgb(0xE8, 0xD0, 0xA0), K.BLACK, 3, math.floor(rh / 3))
        local cols = { bandc[b[1]][2], bandc[b[2]][2], bandc[b[3]][2], tol[b[4]][2] }
        local xs = { 0.25, 0.35, 0.45, 0.72 }
        for i = 1, 4 do
            local bx = x + math.floor(w * xs[i])
            K.fill(bb, bx, ry + 3, math.floor(w * 0.05), rh - 6, cols[i])
            if i == sel then K.border(bb, bx - 6, ry - 12, math.floor(w * 0.05) + 12, rh + 24, 5, K.C.blue) end
        end
        -- palette for the selected band
        local py = ry + rh + 50
        local list = sel == 4 and tol or bandc
        local cw = math.floor(w / 5)
        local chh = math.floor((h - (py - y)) / 2) - 10
        for i, c in ipairs(list) do
            local cx, cy = x + ((i - 1) % 5) * cw, py + math.floor((i - 1) / 5) * (chh + 10)
            K.rbox(bb, cx + 6, cy, cw - 12, chh - 40, c[2], K.BLACK, 2, 12)
            K.drawText(bb, (sel == 4 and c[1]) or ((sel == 3 and "×10^" .. (i - 1)) or (c[1] .. " " .. (i - 1))), 22, cx, cy + chh - 40, cw, 36, K.BLACK)
        end
    end
    local function tap(tx, ty)
        local rh = math.floor(G.bh * 0.28)
        local py = 40 + rh + 50
        if ty < py then
            local xs = { 0.25, 0.35, 0.45, 0.72 }
            for i = 1, 4 do if math.abs(tx - G.bw * (xs[i] + 0.025)) < G.bw * 0.06 then sel = i end end
            G.redraw(); return
        end
        local cw = math.floor(G.bw / 5)
        local chh = math.floor((G.bh - py) / 2) - 10
        local i = math.floor((ty - py) / (chh + 10)) * 5 + math.floor(tx / cw) + 1
        local list = sel == 4 and tol or bandc
        if list[i] then b[sel] = i; if sel < 4 then sel = sel + 1 end; upd() end
    end
    G = K.game{ title = "Resistor Colours", color = K.C.brown, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Band 1", callback = function() sel = 1; G.redraw() end }, { text = "Band 2", callback = function() sel = 2; G.redraw() end },
          { text = "Multiplier", callback = function() sel = 3; G.redraw() end }, { text = "Tolerance", callback = function() sel = 4; G.redraw() end } } } }
    G.set(value()); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_resistor", is_doc_only = false }
