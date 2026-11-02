-- Size Charts: Clothing, shoe and ring size conversions (EU / US / UK)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sizes = function(on_close)
    local K = require("ktkit")
    local function tbl(head, rows)
        local t = { head }
        for _, r in ipairs(rows) do t[#t + 1] = table.concat(r, "   ") end
        return table.concat(t, "\n")
    end
    K.reference("Size Charts", { { name = "Sizes", items = {
        { "Shoes – women", tbl("EU   US   UK   cm", { { 35, 5, 2.5, 22 }, { 36, 6, 3.5, 23 }, { 37, 6.5, 4, 23.5 }, { 38, 7.5, 5, 24 }, { 39, 8.5, 6, 25 }, { 40, 9, 6.5, 25.5 }, { 41, 9.5, 7, 26 }, { 42, 10.5, 8, 27 } }) },
        { "Shoes – men", tbl("EU   US   UK   cm", { { 39, 6.5, 6, 24.5 }, { 40, 7.5, 6.5, 25 }, { 41, 8, 7, 26 }, { 42, 9, 8, 26.5 }, { 43, 10, 9, 27.5 }, { 44, 10.5, 9.5, 28 }, { 45, 11.5, 10.5, 29 }, { 46, 12, 11, 29.5 }, { 47, 13, 12, 30.5 } }) },
        { "Shoes – kids", tbl("EU   US   UK", { { 20, 4.5, 4 }, { 22, 6, 5.5 }, { 24, 7.5, 7 }, { 26, 9, 8.5 }, { 28, 10.5, 10 }, { 30, 12, 11.5 }, { 32, 13.5, 13 }, { 34, 2.5, 1.5 } }) },
        { "Women's clothing", tbl("Intl  EU  US  UK", { { "XS", 34, 2, 6 }, { "S", 36, 4, 8 }, { "M", 38, 6, 10 }, { "M", 40, 8, 12 }, { "L", 42, 10, 14 }, { "XL", 44, 12, 16 }, { "XXL", 46, 14, 18 } }) },
        { "Men's suits/jackets", tbl("Intl  EU  US/UK chest(in)", { { "S", 44, 34 }, { "S", 46, 36 }, { "M", 48, 38 }, { "L", 50, 40 }, { "L", 52, 42 }, { "XL", 54, 44 }, { "XXL", 56, 46 } }) },
        { "Men's shirts (collar)", tbl("Intl  EU(cm)  US/UK(in)", { { "S", 37, 14.5 }, { "M", 39, 15.5 }, { "L", 41, 16 }, { "XL", 43, 17 }, { "XXL", 45, 17.5 } }) },
        { "Rings", tbl("US   UK   EU/ISO  diameter mm", { { 4, "H", 47, 14.9 }, { 5, "J½", 49, 15.7 }, { 6, "L½", 52, 16.5 }, { 7, "O", 54, 17.3 }, { 8, "Q", 57, 18.1 }, { 9, "S", 59, 18.9 }, { 10, "T½", 62, 19.8 }, { 11, "V½", 64, 20.6 }, { 12, "Y", 67, 21.4 } }) },
        { "Bed sizes", "Single (EU) 90×200 cm\nDouble (EU) 140×200\nKing (EU) 160×200 / 180×200\nUS Twin 38×75 in\nUS Full 54×75\nUS Queen 60×80\nUS King 76×80\nUK Single 3ft×6ft3\nUK Double 4ft6×6ft3\nUK King 5ft×6ft6" },
    } } }, on_close, { mono = true })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sizes", is_doc_only = false }
