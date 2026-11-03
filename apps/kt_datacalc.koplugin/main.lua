-- Data & Bitrate: Download/transfer time for a file, and video or audio file size from bitrate and length
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.datacalc = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "datacalc", title = "Data & Bitrate", on_close = on_close, inputs = {
        { key = "size", label = "File size", default = 4.7, num = true },
        { key = "unit", label = "Size unit", default = "GB", choices = { "KB", "MB", "GB", "TB" } },
        { key = "speed", label = "Connection speed (Mbit/s)", default = 50, num = true },
        { key = "rate", label = "Bitrate for size calc (Mbit/s)", default = 5, num = true },
        { key = "mins", label = "Length (minutes)", default = 90, num = true },
    }, compute = function(v)
        local mult = ({ KB = 1e3, MB = 1e6, GB = 1e9, TB = 1e12 })[v.unit] or 1e9
        local bits = v.size * mult * 8
        local function dur(s)
            if s < 60 then return K.fmt(s, 1) .. " s" end
            if s < 3600 then return string.format("%d min %02d s", math.floor(s / 60), math.floor(s % 60)) end
            if s < 86400 * 2 then return string.format("%d h %02d min", math.floor(s / 3600), math.floor(s % 3600 / 60)) end
            return K.fmt(s / 86400, 1) .. " days"
        end
        local sz = v.rate * 1e6 * v.mins * 60 / 8
        local function human(b) if b >= 1e12 then return K.fmt(b / 1e12, 2) .. " TB" elseif b >= 1e9 then return K.fmt(b / 1e9, 2) .. " GB" elseif b >= 1e6 then return K.fmt(b / 1e6, 1) .. " MB" end return K.fmt(b / 1e3, 0) .. " KB" end
        return {
            { "Transfer time", dur(bits / (v.speed * 1e6)) .. " at " .. K.fmt(v.speed, 1) .. " Mbit/s" },
            { "Realistic (~80% efficiency)", dur(bits / (v.speed * 1e6 * 0.8)) },
            { "Over Wi-Fi 4 / 5 / 6 (≈40/200/600)", dur(bits / 40e6) .. " / " .. dur(bits / 200e6) .. " / " .. dur(bits / 600e6) },
            { "Speed in MB/s", K.fmt(v.speed / 8, 2) .. " MB/s" },
            { "File size at bitrate", human(sz) .. " for " .. K.fmt(v.mins, 0) .. " min at " .. K.fmt(v.rate, 2) .. " Mbit/s" },
            { "Binary size", K.fmt(v.size * mult / 1024 ^ (({ KB = 1, MB = 2, GB = 3, TB = 4 })[v.unit] or 3), 3) .. " " .. v.unit:sub(1, 1) .. "iB" },
            { "Typical bitrates", "MP3 0.128–0.32 · HD stream 5 · 4K stream 15–25 · Blu-ray 30–40 Mbit/s" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_datacalc", is_doc_only = false }
