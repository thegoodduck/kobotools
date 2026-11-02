-- Number to Words: Spell numbers in English words (cheques, invoices), plus ordinal form
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.numwords = function(on_close)
    local K = require("ktkit")
    local ONES = { "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen" }
    local TENS = { "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety" }
    local SCALES = { "", "thousand", "million", "billion", "trillion" }
    local function under1000(n)
        local out = {}
        if n >= 100 then out[#out + 1] = ONES[math.floor(n / 100)] .. " hundred"; n = n % 100; if n > 0 then out[#out + 1] = "and" end end
        if n >= 20 then out[#out + 1] = TENS[math.floor(n / 10)] .. (n % 10 > 0 and ("-" .. ONES[n % 10]) or "")
        elseif n > 0 then out[#out + 1] = ONES[n] end
        return table.concat(out, " ")
    end
    local function words(n)
        if n == 0 then return "zero" end
        local neg = n < 0
        n = math.abs(n)
        local parts, i = {}, 1
        while n > 0 and i <= #SCALES do
            local chunk = n % 1000
            if chunk > 0 then table.insert(parts, 1, under1000(chunk) .. (SCALES[i] ~= "" and (" " .. SCALES[i]) or "")) end
            n = math.floor(n / 1000); i = i + 1
        end
        return (neg and "minus " or "") .. table.concat(parts, ", ")
    end
    local function ordinal(w)
        local map = { one = "first", two = "second", three = "third", five = "fifth", eight = "eighth", nine = "ninth", twelve = "twelfth" }
        local last = w:match("([%a]+)$")
        if map[last] then return w:gsub(last .. "$", map[last]) end
        if last:find("y$") then return w:gsub("y$", "ieth") end
        return w .. "th"
    end
    K.calcApp{ app = "numwords", title = "Number to Words", on_close = on_close,
        inputs = { { key = "n", label = "Number (decimals = cents)", default = "1234.56" } },
        compute = function(v)
            local whole, frac = tostring(v.n):match("^(%-?%d+)%.?(%d*)$")
            if not whole then return "Enter a number" end
            local w = words(tonumber(whole))
            local cents = frac ~= "" and tonumber((frac .. "00"):sub(1, 2)) or 0
            return { { "In words", w }, { "Cheque style", w:gsub("^%l", string.upper) .. " and " .. string.format("%02d", cents) .. "/100" },
                { "Ordinal", ordinal(w) }, { "Cents", cents > 0 and words(cents) or "none" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_numwords", is_doc_only = false }
