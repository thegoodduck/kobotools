-- Sun Today: Live images of the Sun from NASA's Solar Dynamics Observatory in ten colourful wavelengths
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sunimages = function(on_close)
    local K = require("ktkit")
    local W = {
        { "0171", "171 Å — gold: quiet corona and coronal loops (600,000 °C)" }, { "0193", "193 Å — bronze: corona and hot flare plasma; dark coronal holes" },
        { "0304", "304 Å — red: chromosphere and filaments (50,000 °C)" }, { "0211", "211 Å — purple: active regions (2 million °C)" },
        { "0131", "131 Å — teal: the hottest flare material (10 million °C)" }, { "0335", "335 Å — blue: active-region corona (2.5 million °C)" },
        { "0094", "94 Å — green: flaring regions (6 million °C)" }, { "1600", "1600 Å — yellow: upper photosphere and transition region" },
        { "HMIIC", "Visible light: sunspots on the photosphere" }, { "HMIB", "Magnetogram: magnetic field, white = north, black = south" },
    }
    local sources = {}
    for _, w in ipairs(W) do
        sources[#sources + 1] = { w[2]:match("^(.-) —") or w[2]:sub(1, 20), get = function()
            return "https://sdo.gsfc.nasa.gov/assets/img/latest/latest_1024_" .. w[1] .. ".jpg", w[2] .. " · NASA/SDO, updated every ~15 min"
        end }
    end
    K.imageViewer{ title = "Sun Today", color = K.C.orange, bg = K.BLACK, on_close = on_close, sources = sources }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sunimages", is_doc_only = false }
