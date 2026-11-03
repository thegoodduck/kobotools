-- Concrete & Gravel: Volume for slabs, footings and post holes; bags of concrete, gravel tonnes and cost
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.concrete = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "concrete", title = "Concrete & Gravel", on_close = on_close, inputs = {
        { key = "shape", label = "Shape", default = "Slab", choices = { "Slab", "Round post holes" } },
        { key = "l", label = "Length (m) / hole diameter (cm)", default = 3, num = true },
        { key = "w", label = "Width (m) / hole depth (cm)", default = 2, num = true },
        { key = "d", label = "Depth (cm) / number of holes", default = 10, num = true },
        { key = "bag", label = "Bag size (kg)", default = 30, num = true },
    }, compute = function(v)
        local vol
        if v.shape == "Slab" then vol = v.l * v.w * v.d / 100
        else local r = v.l / 200; vol = math.pi * r * r * (v.w / 100) * v.d end
        local withWaste = vol * 1.1
        local bags = math.ceil(withWaste * 2200 / v.bag)
        return {
            { "Volume", K.fmt(vol, 3) .. " m³ (+10% waste: " .. K.fmt(withWaste, 3) .. " m³)" },
            { "Pre-mix bags", bags .. " × " .. v.bag .. " kg" },
            { "Ready-mix truck", withWaste > 1 and "worth considering above ~1 m³" or "bags are fine" },
            { "Gravel for the same volume", K.fmt(withWaste * 1.6, 2) .. " tonnes" },
            { "Water (approx.)", K.fmt(bags * v.bag * 0.12, 0) .. " litres" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_concrete", is_doc_only = false }
