-- ASCII Table: ASCII and Latin-1 codes in dec, hex, octal and binary
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ascii = function(on_close)
    local K = require("ktkit")
    local items = {}
    local names = { [0] = "NUL", "SOH", "STX", "ETX", "EOT", "ENQ", "ACK", "BEL", "BS", "TAB", "LF", "VT", "FF", "CR", "SO", "SI",
        "DLE", "DC1", "DC2", "DC3", "DC4", "NAK", "SYN", "ETB", "CAN", "EM", "SUB", "ESC", "FS", "GS", "RS", "US", "SPACE" }
    local function bin(n) local s = "" for i = 7, 0, -1 do s = s .. (math.floor(n / 2 ^ i) % 2) end return s end
    local util = require("util")
    for c = 0, 255 do
        if c < 127 or c >= 160 then
            local ch = names[c] or (c == 127 and "DEL") or util.unicodeCodepointToUtf8(c)
            items[#items + 1] = { text = string.format("%3d   %s", c, ch), mandatory = string.format("0x%02X  0%03o", c, c), callback = function()
                K.viewer("Character " .. c, string.format("Char: %s\nDecimal: %d\nHex: 0x%02X\nOctal: 0%03o\nBinary: %s\nHTML: &#%d;\nUnicode: U+%04X", ch, c, c, c, bin(c), c, c), { font_size = 34 })
            end }
        end
    end
    K.menu{ title = "ASCII / Latin-1", items = items, on_close = on_close, per_page = 14 }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ascii", is_doc_only = false }
