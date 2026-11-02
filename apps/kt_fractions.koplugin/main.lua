-- Fractions: Fraction calculator: add, subtract, multiply, divide, simplify
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fractions = function(on_close)
    local K = require("ktkit")
    local function gcd(a, b) a, b = math.abs(a), math.abs(b) while b ~= 0 do a, b = b, a % b end return a end
    local function parse(s)
        s = tostring(s or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
        local w, n, d = s:match("^(%-?%d+) (%d+)/(%d+)$")
        if w then w, n, d = tonumber(w), tonumber(n), tonumber(d); return (w < 0 and -1 or 1) * (math.abs(w) * d + n), d end
        n, d = s:match("^(%-?%d+)/(%-?%d+)$")
        if n then return tonumber(n), tonumber(d) end
        local x = tonumber(s)
        if x then
            local den = 1
            while x * den ~= math.floor(x * den) and den < 1e6 do den = den * 10 end
            return x * den, den
        end
        return nil
    end
    local function norm(n, d)
        if d == 0 then return nil end
        if d < 0 then n, d = -n, -d end
        local g = gcd(n, d); if g == 0 then g = 1 end
        return n / g, d / g
    end
    local function show(n, d)
        if not n then return "undefined" end
        if d == 1 then return tostring(math.floor(n)) end
        local s = string.format("%d/%d", n, d)
        if math.abs(n) > d then
            local w = (n < 0 and -1 or 1) * math.floor(math.abs(n) / d)
            s = s .. string.format("  =  %d %d/%d", w, math.abs(n) - math.abs(w) * d, d)
        end
        return s .. string.format("  ≈ %s", K.fmt(n / d, 6))
    end
    K.calcApp{ app = "fractions", title = "Fractions", on_close = on_close,
        inputs = { { key = "a", label = "First (e.g. 3/4 or 1 1/2)", default = "3/4" }, { key = "b", label = "Second", default = "2/3" } },
        compute = function(v)
            local an, ad = parse(v.a); local bn, bd = parse(v.b)
            if not an or not bn then return "Enter fractions like 3/4, 1 1/2 or 0.25" end
            return { { "A", show(norm(an, ad)) }, { "B", show(norm(bn, bd)) },
                { "A + B", show(norm(an * bd + bn * ad, ad * bd)) }, { "A − B", show(norm(an * bd - bn * ad, ad * bd)) },
                { "A × B", show(norm(an * bn, ad * bd)) }, { "A ÷ B", bn ~= 0 and show(norm(an * bd, ad * bn)) or "undefined" },
                { "Compare", (an * bd > bn * ad) and "A > B" or ((an * bd < bn * ad) and "A < B" or "A = B") } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fractions", is_doc_only = false }
