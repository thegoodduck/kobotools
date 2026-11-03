-- Chmod Calculator: Unix file permissions: tap read/write/execute boxes to get octal and symbolic modes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chmod = function(on_close)
    local K = require("ktkit")
    local st = K.settings("chmod")
    local bits = st:readSetting("bits") or { 1, 1, 1, 1, 0, 1, 1, 0, 1 }
    local G
    local LBL = { "Owner", "Group", "Others" }
    local RWX = { "Read", "Write", "Exec" }
    local function octal() local s = "" for g = 0, 2 do s = s .. (bits[g * 3 + 1] * 4 + bits[g * 3 + 2] * 2 + bits[g * 3 + 3]) end return s end
    local function sym() local s = "" for i = 1, 9 do s = s .. (bits[i] == 1 and ({ "r", "w", "x" })[(i - 1) % 3 + 1] or "-") end return s end
    local function paint(bb, x, y, w, h)
        local cw, ch = math.floor((w - 200) / 3), math.floor((h - 300) / 3)
        for c = 1, 3 do K.drawText(bb, RWX[c], 32, x + 200 + (c - 1) * cw, y, cw, 60, K.BLACK, true) end
        for g = 1, 3 do
            K.drawText(bb, LBL[g], 32, x, y + 60 + (g - 1) * ch, 200, ch, K.BLACK, true)
            for c = 1, 3 do
                local on = bits[(g - 1) * 3 + c] == 1
                K.rbox(bb, x + 200 + (c - 1) * cw + 10, y + 70 + (g - 1) * ch, cw - 20, ch - 20, on and K.SEQ[c] or K.WHITE, K.BLACK, 3, 16)
                K.drawText(bb, on and "✓" or "", 60, x + 200 + (c - 1) * cw, y + 60 + (g - 1) * ch, cw, ch, K.WHITE, true)
            end
        end
        K.drawText(bb, octal() .. "   " .. sym(), 70, x, y + h - 200, w, 100, K.C.navy, true)
        K.drawText(bb, "chmod " .. octal() .. " file", 32, x, y + h - 90, w, 60, K.DARK)
    end
    G = K.game{ title = "Chmod Calculator", color = K.C.navy, paint = paint, on_close = on_close,
        tap = function(tx, ty)
            local cw, ch = math.floor((G.bw - 200) / 3), math.floor((G.bh - 300) / 3)
            local c, g = math.floor((tx - 200) / cw) + 1, math.floor((ty - 60) / ch) + 1
            if c >= 1 and c <= 3 and g >= 1 and g <= 3 then local i = (g - 1) * 3 + c; bits[i] = 1 - bits[i]; st:saveSetting("bits", bits); st:flush(); G.redraw() end
        end,
        rows = { { { text = "644", callback = function() bits = { 1, 1, 0, 1, 0, 0, 1, 0, 0 }; G.redraw() end }, { text = "755", callback = function() bits = { 1, 1, 1, 1, 0, 1, 1, 0, 1 }; G.redraw() end },
            { text = "600", callback = function() bits = { 1, 1, 0, 0, 0, 0, 0, 0, 0 }; G.redraw() end }, { text = "777", callback = function() bits = { 1, 1, 1, 1, 1, 1, 1, 1, 1 }; G.redraw() end },
            { text = "Octal…", callback = function() K.input("Octal mode", "e.g. 750", function(t) if t:match("^[0-7][0-7][0-7]$") then for g = 0, 2 do local n = tonumber(t:sub(g + 1, g + 1)); bits[g * 3 + 1] = math.floor(n / 4); bits[g * 3 + 2] = math.floor(n / 2) % 2; bits[g * 3 + 3] = n % 2 end G.redraw() end end, octal(), true) end } } } }
    G.set("Tap boxes to toggle permissions"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chmod", is_doc_only = false }
