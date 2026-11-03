-- Sun Now: The Sun right now in many wavelengths from NASA's Solar Dynamics Observatory
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sunnow = function(on_close)
    local K = require("ktkit")
    local function sdo(code, name, what)
        return { name, get = function() return "https://sdo.gsfc.nasa.gov/assets/img/latest/latest_1024_" .. code .. ".jpg", name .. ": " .. what .. " (NASA SDO, latest image)" end }
    end
    K.imageViewer{ title = "Sun Now", color = K.C.orange, on_close = on_close, sources = {
        sdo("0171", "AIA 171 Å", "the quiet corona and coronal loops, about 600,000 °C"),
        sdo("0304", "AIA 304 Å", "the chromosphere and prominences"),
        sdo("0193", "AIA 193 Å", "the corona and hot flare plasma; dark areas are coronal holes"),
        sdo("0211", "AIA 211 Å", "active regions of the corona"),
        sdo("0131", "AIA 131 Å", "the hottest flaring regions, about 10 million °C"),
        sdo("HMIIC", "HMI visible", "the visible surface with sunspots"),
        sdo("HMIB", "HMI magnetogram", "magnetic field: black and white are opposite polarities"),
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sunnow", is_doc_only = false }
