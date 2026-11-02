-- Base64 & URL: Encode/decode Base64, URL-encoding, hex and ROT13
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.base64 = function(on_close)
    local K = require("ktkit")
    local sha = require("ffi/sha2")
    K.calcApp{ app = "base64", title = "Encoders", on_close = on_close, mono = true,
        inputs = { { key = "t", label = "Input", default = "Hello, Kobo!", multiline = true } },
        compute = function(v)
            local t = v.t or ""
            local okd, dec = pcall(sha.base64_to_bin, (t:gsub("%s", "")))
            local hex = t:gsub(".", function(c) return string.format("%02x", c:byte()) end)
            local unhex = t:match("^[%x%s]+$") and (t:gsub("%s", ""):gsub("(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) or "(not hex)"
            local rot = t:gsub("%a", function(c) local b = c:byte() < 97 and 65 or 97; return string.char((c:byte() - b + 13) % 26 + b) end)
            local urld = t:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
            return { { "Base64 encode", sha.bin_to_base64(t) }, { "Base64 decode", okd and dec or "(invalid)" },
                { "URL encode", K.urlencode(t) }, { "URL decode", urld }, { "Hex", hex }, { "From hex", unhex }, { "ROT13", rot },
                { "Reversed", t:reverse() }, { "UPPER", t:upper() }, { "lower", t:lower() } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_base64", is_doc_only = false }
