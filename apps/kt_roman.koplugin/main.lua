-- Roman Numerals: Convert between Arabic and Roman numerals with a quiz
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.roman = function(on_close)
    local K = require("ktkit")
    local vals = { { 1000, "M" }, { 900, "CM" }, { 500, "D" }, { 400, "CD" }, { 100, "C" }, { 90, "XC" }, { 50, "L" }, { 40, "XL" }, { 10, "X" }, { 9, "IX" }, { 5, "V" }, { 4, "IV" }, { 1, "I" } }
    local function toRoman(n)
        if n < 1 or n > 3999 then return "(1–3999 only)" end
        local s = ""
        for _, p in ipairs(vals) do while n >= p[1] do s = s .. p[2]; n = n - p[1] end end
        return s
    end
    local function fromRoman(s)
        s = s:upper()
        local map = { I = 1, V = 5, X = 10, L = 50, C = 100, D = 500, M = 1000 }
        local total, prev = 0, 0
        for i = #s, 1, -1 do
            local v = map[s:sub(i, i)]
            if not v then return nil end
            if v < prev then total = total - v else total = total + v; prev = v end
        end
        return total
    end
    K.calcApp{ app = "roman", title = "Roman Numerals", on_close = on_close,
        inputs = { { key = "n", label = "Number or numeral", default = "2026" } },
        compute = function(v)
            local t = tostring(v.n or ""):gsub("%s", "")
            local n = tonumber(t)
            local out = {}
            if n then
                out[#out + 1] = { "Roman", toRoman(math.floor(n)) }
            else
                local r = fromRoman(t)
                out[#out + 1] = { "Arabic", r and tostring(r) or "(not a numeral)" }
                if r then out[#out + 1] = { "Canonical form", toRoman(r) } end
            end
            out[#out + 1] = { "This year", os.date("%Y") .. " = " .. toRoman(tonumber(os.date("%Y"))) }
            out[#out + 1] = { "Symbols", "I=1 V=5 X=10 L=50 C=100 D=500 M=1000" }
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_roman", is_doc_only = false }
