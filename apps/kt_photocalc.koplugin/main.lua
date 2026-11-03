-- Photo Calculator: Depth of field, hyperfocal distance, exposure value and the 500 rule for star photos
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.photocalc = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "photocalc", title = "Photo Calculator", on_close = on_close, inputs = {
        { key = "f", label = "Focal length (mm)", default = 50, num = true },
        { key = "n", label = "Aperture f/", default = 8, num = true },
        { key = "d", label = "Focus distance (m)", default = 5, num = true },
        { key = "sensor", label = "Sensor", default = "Full frame", choices = { "Full frame", "APS-C (1.5×)", "APS-C Canon (1.6×)", "Micro 4/3 (2×)", "1-inch (2.7×)", "Phone (≈6×)" } },
        { key = "t", label = "Shutter (seconds, e.g. 0.008 = 1/125)", default = 0.008, num = true },
        { key = "iso", label = "ISO", default = 100, num = true },
    }, compute = function(v)
        local crop = ({ ["Full frame"] = 1, ["APS-C (1.5×)"] = 1.5, ["APS-C Canon (1.6×)"] = 1.6, ["Micro 4/3 (2×)"] = 2, ["1-inch (2.7×)"] = 2.7, ["Phone (≈6×)"] = 6 })[v.sensor] or 1
        local c = 0.03 / crop
        local f, N, s = v.f, v.n, v.d * 1000
        local H = f * f / (N * c) + f
        local near = s * (H - f) / (H + s - 2 * f)
        local far = s < H and s * (H - f) / (H - s) or math.huge
        local ev = math.log(N * N / v.t) / math.log(2) - math.log(v.iso / 100) / math.log(2)
        local light = ev >= 15 and "bright sun" or (ev >= 12 and "cloudy day" or (ev >= 9 and "shade / sunset" or (ev >= 5 and "indoors" or (ev >= 0 and "night street" or "night sky"))))
        return {
            { "Near limit", K.fmt(near / 1000, 2) .. " m" },
            { "Far limit", far == math.huge and "infinity" or (K.fmt(far / 1000, 2) .. " m") },
            { "Depth of field", far == math.huge and "infinite" or (K.fmt((far - near) / 1000, 2) .. " m") },
            { "Hyperfocal distance", K.fmt(H / 1000, 2) .. " m (focus here: sharp from " .. K.fmt(H / 2000, 2) .. " m to infinity)" },
            { "35 mm equivalent", K.fmt(f * crop, 0) .. " mm, f/" .. K.fmt(N * crop, 1) .. " (depth)" },
            { "Exposure value (EV100)", K.fmt(ev, 1) .. " — suits " .. light },
            { "Shutter", v.t >= 1 and (K.fmt(v.t, 1) .. " s") or ("1/" .. K.fmt(1 / v.t, 0) .. " s") },
            { "500 rule (stars)", K.fmt(500 / (f * crop), 1) .. " s max before star trails" },
            { "Handheld minimum", "1/" .. K.fmt(f * crop, 0) .. " s" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_photocalc", is_doc_only = false }
