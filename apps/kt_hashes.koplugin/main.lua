-- Hash Calculator: MD5, SHA-1, SHA-256 and SHA-512 of any text
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hashes = function(on_close)
    local K = require("ktkit")
    local sha = require("ffi/sha2")
    K.calcApp{ app = "hashes", title = "Hash Calculator", on_close = on_close, mono = true,
        inputs = { { key = "t", label = "Text", default = "hello", multiline = true } },
        compute = function(v)
            local t = v.t or ""
            return { { "Length", #t .. " bytes" }, { "MD5", sha.md5(t) }, { "SHA-1", sha.sha1(t) }, { "SHA-256", sha.sha256(t) },
                { "SHA-512", sha.sha512(t) }, { "Base64", sha.bin_to_base64(t) } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hashes", is_doc_only = false }
