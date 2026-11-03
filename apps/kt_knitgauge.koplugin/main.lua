-- Knitting Gauge: Turn your swatch gauge into cast-on stitches and rows for any size; resize patterns
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.knitgauge = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "knitgauge", title = "Knitting Gauge", on_close = on_close, inputs = {
        { key = "st", label = "Stitches in swatch", default = 22, num = true },
        { key = "rows", label = "Rows in swatch", default = 30, num = true },
        { key = "sw", label = "Swatch size (cm)", default = 10, num = true },
        { key = "w", label = "Target width (cm)", default = 50, num = true },
        { key = "h", label = "Target length (cm)", default = 60, num = true },
        { key = "pst", label = "Pattern's stitch gauge (per 10 cm, 0 = skip)", default = 20, num = true },
        { key = "pcast", label = "Pattern's cast-on stitches", default = 100, num = true },
    }, compute = function(v)
        local spc, rpc = v.st / v.sw, v.rows / v.sw
        local cast = math.floor(spc * v.w + 0.5)
        local out = {
            { "Stitches per cm", K.fmt(spc, 2) .. "  (" .. K.fmt(spc * 2.54, 1) .. " per inch)" },
            { "Rows per cm", K.fmt(rpc, 2) .. "  (" .. K.fmt(rpc * 2.54, 1) .. " per inch)" },
            { "Cast on", cast .. " stitches (even: " .. (cast % 2 == 0 and cast or cast + 1) .. ")" },
            { "Rows to knit", tostring(math.floor(rpc * v.h + 0.5)) },
        }
        if v.pst > 0 then
            local ratio = (v.st / v.sw * 10) / v.pst
            out[#out + 1] = { "Pattern cast-on at your gauge", math.floor(v.pcast * ratio + 0.5) .. " stitches (×" .. K.fmt(ratio, 3) .. ")" }
            out[#out + 1] = { "Pattern width at your gauge if unchanged", K.fmt(v.pcast / spc, 1) .. " cm instead of " .. K.fmt(v.pcast / (v.pst / 10), 1) .. " cm" }
        end
        return out
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_knitgauge", is_doc_only = false }
