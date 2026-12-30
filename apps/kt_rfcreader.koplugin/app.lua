-- RFC Reader: Read internet standards (RFCs) as plain text: HTTP, TCP, email, the famous April Fools ones
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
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
    local items = { { text = "⌕ Open RFC by number…", callback = function() K.input("RFC number", "e.g. 2324", function(t) local n = typed(t, "RFC number", true); if n then read(n) end end, "", true) end } }
    for _, f in ipairs(FAMOUS) do items[#items + 1] = { text = f[2], mandatory = "RFC " .. f[1], callback = function() read(f[1]) end } end
    K.menu{ title = "RFC Reader", items = items, on_close = on_close }
end
