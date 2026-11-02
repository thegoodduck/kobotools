-- Barcode Maker: Draw EAN-13 barcodes (with check digit) big on the screen for scanning
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.barcode = function(on_close)
    local K = require("ktkit")
    local st = K.settings("barcode")
    local code = st:readSetting("code", "590123412345")
    local L_ = { "0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011" }
    local G_ = { "0100111", "0110011", "0011011", "0100001", "0011101", "0111001", "0000101", "0010001", "0001001", "0010111" }
    local R_ = { "1110010", "1100110", "1101100", "1000010", "1011100", "1001110", "1010000", "1000100", "1001000", "1110100" }
    local PAR = { "LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL" }
    local function check(d12)
        local s = 0
        for i = 1, 12 do s = s + tonumber(d12:sub(i, i)) * (i % 2 == 0 and 3 or 1) end
        return (10 - s % 10) % 10
    end
    local function bits(full)
        local first = tonumber(full:sub(1, 1))
        local b = "101"
        for i = 2, 7 do
            local d = tonumber(full:sub(i, i)) + 1
            b = b .. (PAR[first + 1]:sub(i - 1, i - 1) == "L" and L_[d] or G_[d])
        end
        b = b .. "01010"
        for i = 8, 13 do b = b .. R_[tonumber(full:sub(i, i)) + 1] end
        return b .. "101"
    end
    local G
    local function full() local d = code:gsub("%D", ""):sub(1, 12); d = d .. string.rep("0", 12 - #d); return d .. check(d) end
    local function paint(bb, x, y, w, h)
        local f = full()
        local b = bits(f)
        local mw = math.floor((w - 60) / #b)
        local bw = mw * #b
        local ox = x + math.floor((w - bw) / 2)
        local bh = math.floor(h * 0.55)
        K.fill(bb, x, y, w, h, K.WHITE)
        for i = 1, #b do
            if b:sub(i, i) == "1" then
                local guard = i <= 3 or (i >= 46 and i <= 50) or i > #b - 3
                K.fill(bb, ox + (i - 1) * mw, y + 60, mw, bh + (guard and 40 or 0), K.BLACK)
            end
        end
        K.drawText(bb, f:sub(1, 1) .. "  " .. f:sub(2, 7) .. "  " .. f:sub(8, 13), 56, x, y + 80 + bh, w, 80, K.BLACK, true)
        K.drawText(bb, "Check digit: " .. f:sub(13), 30, x, y + 180 + bh, w, 50, K.C.blue)
    end
    G = K.game{ title = "Barcode Maker", color = K.BLACK, paint = paint, on_close = on_close, rows = {
        { { text = "Enter digits…", callback = function() K.input("12 digits (check digit is added)", "", function(t) code = t; st:saveSetting("code", t); st:flush(); G.set("EAN-13 " .. full()); G.redraw(true) end, code, true) end },
          { text = "Random", callback = function() local t = "" for _ = 1, 12 do t = t .. math.random(0, 9) end code = t; G.set("EAN-13 " .. full()); G.redraw(true) end } } } }
    G.set("EAN-13 " .. full()); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_barcode", is_doc_only = false }
