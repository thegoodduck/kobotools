-- Satellite Earth: Near-live colour satellite views of Earth from NOAA's GOES weather satellites
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.satellite = function(on_close)
    local K = require("ktkit")
    local B = "https://cdn.star.nesdis.noaa.gov/"
    local V = {
        { "Americas & Atlantic (GOES-East full disk)", "GOES19/ABI/FD/GEOCOLOR/1808x1808.jpg" },
        { "Pacific (GOES-West full disk)", "GOES18/ABI/FD/GEOCOLOR/1808x1808.jpg" },
        { "Continental USA", "GOES19/ABI/CONUS/GEOCOLOR/1250x750.jpg" },
        { "Northeast USA & eastern Canada", "GOES19/ABI/SECTOR/ne/GEOCOLOR/1200x1200.jpg" },
        { "Southeast USA", "GOES19/ABI/SECTOR/se/GEOCOLOR/1200x1200.jpg" },
        { "Upper Mississippi Valley", "GOES19/ABI/SECTOR/umv/GEOCOLOR/1200x1200.jpg" },
        { "Southern Mississippi Valley", "GOES19/ABI/SECTOR/smv/GEOCOLOR/1200x1200.jpg" },
        { "Southern Plains", "GOES19/ABI/SECTOR/sp/GEOCOLOR/1200x1200.jpg" },
        { "Puerto Rico & Caribbean", "GOES19/ABI/SECTOR/pr/GEOCOLOR/1200x1200.jpg" },
        { "Pacific Northwest", "GOES18/ABI/SECTOR/pnw/GEOCOLOR/1200x1200.jpg" },
        { "Pacific Southwest", "GOES18/ABI/SECTOR/psw/GEOCOLOR/1200x1200.jpg" },
        { "Alaska", "GOES18/ABI/SECTOR/ak/GEOCOLOR/1000x1000.jpg" },
        { "Hawaii", "GOES18/ABI/SECTOR/hi/GEOCOLOR/1200x1200.jpg" },
    }
    local sources = {}
    for _, v in ipairs(V) do sources[#sources + 1] = { v[1], get = function() return B .. v[2], v[1] .. " · GeoColor, refreshed every 5–10 minutes (night side shows city lights)" end } end
    K.imageViewer{ title = "Satellite Earth", color = K.C.blue, bg = K.BLACK, on_close = on_close, sources = sources }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_satellite", is_doc_only = false }
