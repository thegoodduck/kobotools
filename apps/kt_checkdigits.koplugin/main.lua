-- Check Digits: Validate credit-card (Luhn), ISBN-10/13 and IBAN numbers; convert ISBN-10 to 13
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.checkdigits = function(on_close)
    local K = require("ktkit")
    local function luhn(s)
        local sum, alt = 0, false
        for i = #s, 1, -1 do
            local n = tonumber(s:sub(i, i))
            if alt then n = n * 2; if n > 9 then n = n - 9 end end
            sum = sum + n; alt = not alt
        end
        return sum % 10 == 0
    end
    local function isbn10(s) if #s ~= 10 then return nil end local sum = 0 for i = 1, 10 do local ch = s:sub(i, i); local n = (ch == "X" or ch == "x") and 10 or tonumber(ch); if not n then return false end sum = sum + n * (11 - i) end return sum % 11 == 0 end
    local function isbn13(s) if #s ~= 13 then return nil end local sum = 0 for i = 1, 13 do sum = sum + tonumber(s:sub(i, i)) * (i % 2 == 0 and 3 or 1) end return sum % 10 == 0 end
    local function to13(s)
        local b = "978" .. s:sub(1, 9)
        local sum = 0 for i = 1, 12 do sum = sum + tonumber(b:sub(i, i)) * (i % 2 == 0 and 3 or 1) end
        return b .. ((10 - sum % 10) % 10)
    end
    local function iban(s)
        s = s:upper():gsub("%s", "")
        if #s < 15 then return nil end
        local r = s:sub(5) .. s:sub(1, 4)
        local num = r:gsub("%a", function(c) return tostring(c:byte() - 55) end)
        local rem = 0
        for i = 1, #num do rem = (rem * 10 + tonumber(num:sub(i, i))) % 97 end
        return rem == 1
    end
    K.calcApp{ app = "checkdigits", title = "Check Digits", on_close = on_close,
        inputs = { { key = "n", label = "Number (card, ISBN or IBAN)", default = "978-0-306-40615-7" } },
        compute = function(v)
            local raw = tostring(v.n or "")
            local d = raw:gsub("[%s%-]", "")
            local out = {}
            if d:match("^%d+$") and #d >= 12 and #d <= 19 then out[#out + 1] = { "Luhn (card) check", luhn(d) and "valid" or "INVALID" } end
            if d:match("^%d%d%d%d%d%d%d%d%d[%dXx]$") then
                local ok = isbn10(d)
                out[#out + 1] = { "ISBN-10", ok and "valid" or "INVALID" }
                if ok then out[#out + 1] = { "As ISBN-13", to13(d) } end
            end
            if d:match("^%d+$") and #d == 13 then out[#out + 1] = { "ISBN-13 / EAN-13", isbn13(d) and "valid" or "INVALID" } end
            if raw:match("^%s*%a%a%d%d") then local r = iban(raw); out[#out + 1] = { "IBAN", r == nil and "too short" or (r and "valid" or "INVALID") } end
            if #out == 0 then out[1] = { "Not recognised", "enter a card number, ISBN or IBAN" } end
            out[#out + 1] = { "Digits", #d }
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_checkdigits", is_doc_only = false }
