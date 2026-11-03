-- RFC Reader: Read internet standards (RFCs) as plain text: HTTP, TCP, email, the famous April Fools ones
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.rfcreader = function(on_close)
    local K = require("ktkit")
    local st = K.settings("rfcreader")
    local FAMOUS = { { 791, "Internet Protocol (IPv4)" }, { 793, "Transmission Control Protocol" }, { 1034, "DNS concepts" }, { 1149, "IP over Avian Carriers (April 1)" }, { 1918, "Private address space" },
        { 2324, "Hyper Text Coffee Pot Control Protocol (April 1)" }, { 2616, "HTTP/1.1 (classic)" }, { 3339, "Date and time on the Internet" }, { 4180, "CSV format" }, { 5321, "SMTP email" },
        { 6749, "OAuth 2.0" }, { 7230, "HTTP/1.1 message syntax" }, { 8259, "JSON" }, { 9110, "HTTP semantics" }, { 1925, "The Twelve Networking Truths (April 1)" }, { 2119, "MUST, SHOULD, MAY" } }
    local function read(n)
        local recent = st:readSetting("recent") or {}
        table.insert(recent, 1, n); while #recent > 10 do table.remove(recent) end
        st:saveSetting("recent", recent); st:flush()
        K.work("Downloading RFC " .. n .. "…", function() return K.fetch("https://www.rfc-editor.org/rfc/rfc" .. n .. ".txt", nil, 600000) end, function(body)
            if not body or #body < 100 then K.info("RFC " .. n .. " not found.") return end
            body = body:gsub("\f", ""):gsub("\r", "")
            K.viewer("RFC " .. n, body, { mono = true, font_size = 13 })
        end)
    end
    local items = { { text = "⌕ Open RFC by number…", callback = function() K.input("RFC number", "e.g. 2324", function(t) local n = tonumber(t); if n then read(math.floor(n)) end end, "", true) end } }
    for _, f in ipairs(FAMOUS) do items[#items + 1] = { text = f[2], mandatory = "RFC " .. f[1], callback = function() read(f[1]) end } end
    K.menu{ title = "RFC Reader", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_rfcreader", is_doc_only = false }
