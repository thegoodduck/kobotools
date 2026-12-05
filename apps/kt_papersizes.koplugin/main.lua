-- Paper Sizes: ISO A/B/C, US letter/legal, photo and envelope sizes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.papersizes = function(on_close)
    local K = require("ktkit")
    local items = {}
    local function add(sec, name, w, h) items[#items + 1] = { name, string.format("%s\n\n%g × %g mm\n%.2f × %.2f in\n%d × %d px at 300 dpi", name, w, h, w / 25.4, h / 25.4, math.floor(w / 25.4 * 300), math.floor(h / 25.4 * 300)), string.format("%g × %g mm", w, h) } end -- right column: the size
    local A = { { 841, 1189 } }
    for i = 1, 10 do A[i + 1] = { math.floor(A[i][2] / 2), A[i][1] } end
    for i = 0, 8 do add("ISO", "A" .. i, A[i + 1][1], A[i + 1][2]) end
    local B = { { 1000, 1414 } }
    for i = 1, 6 do B[i + 1] = { math.floor(B[i][2] / 2), B[i][1] } end
    for i = 0, 6 do add("ISO", "B" .. i, B[i + 1][1], B[i + 1][2]) end
    add("US", "Letter", 215.9, 279.4); add("US", "Legal", 215.9, 355.6); add("US", "Tabloid / Ledger", 279.4, 431.8)
    add("US", "Executive", 184.1, 266.7); add("Envelope", "DL", 110, 220); add("Envelope", "C5", 162, 229); add("Envelope", "C6", 114, 162)
    add("Envelope", "US #10", 104.8, 241.3); add("Photo", "4×6 in", 101.6, 152.4); add("Photo", "5×7 in", 127, 177.8); add("Photo", "8×10 in", 203.2, 254)
    add("Device", "Kobo Clara Colour screen", 90.8, 122.6); add("Card", "Business card (EU)", 85, 55); add("Card", "Credit card ID-1", 85.6, 53.98)
    K.reference("Paper Sizes", { { name = "Sizes", items = items } }, on_close, { mandatory = true, font_size = 34 })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_papersizes", is_doc_only = false }
