-- Number Theory: Prime test, factorisation, divisors, GCD/LCM, Fibonacci
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.primes = function(on_close)
    local K = require("ktkit")
    local function factor(n)
        local f = {}
        local d = 2
        while d * d <= n do
            while n % d == 0 do f[#f + 1] = d; n = n / d end
            d = d + (d == 2 and 1 or 2)
        end
        if n > 1 then f[#f + 1] = n end
        return f
    end
    local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end
    K.calcApp{ app = "primes", title = "Number Theory", on_close = on_close,
        inputs = { { key = "n", label = "N", default = 360, num = true }, { key = "m", label = "M (for GCD/LCM)", default = 84, num = true } },
        compute = function(v)
            local n, m = math.floor(math.abs(v.n or 0)), math.floor(math.abs(v.m or 0))
            if n < 1 or n > 1e13 then return "N must be 1…10^13" end
            local f = factor(n)
            local divs = {}
            for d = 1, math.floor(math.sqrt(n)) do if n % d == 0 then divs[#divs + 1] = d; if d ~= n / d then divs[#divs + 1] = n / d end end end
            table.sort(divs)
            local sum = 0 for _, d in ipairs(divs) do sum = sum + d end
            local ds = {} for i = 1, math.min(40, #divs) do ds[i] = string.format("%d", divs[i]) end
            local fs = {} for i, p in ipairs(f) do fs[i] = string.format("%d", p) end
            local nextp = n + 1 while #factor(nextp) > 1 do nextp = nextp + 1 end
            local a, b, fib = 0, 1, false
            while a <= n do if a == n then fib = true end a, b = b, a + b end
            local g = m > 0 and gcd(n, m) or 0
            return { { "Prime?", (#f == 1 and n > 1) and "Yes, prime" or "No" }, { "Factors", table.concat(fs, " × ") },
                { "Divisors (" .. #divs .. ")", table.concat(ds, ", ") .. (#divs > 40 and "…" or "") },
                { "Sum of divisors", string.format("%d", sum) }, { "Perfect?", (sum - n == n) and "Yes" or "No" },
                { "Next prime", string.format("%d", nextp) }, { "Fibonacci?", fib and "Yes" or "No" },
                { "GCD(N,M)", string.format("%d", g) }, { "LCM(N,M)", g > 0 and string.format("%d", n / g * m) or "—" },
                { "Binary", (function() local s, x = "", n while x > 0 do s = (x % 2) .. s; x = math.floor(x / 2) end return s end)() } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_primes", is_doc_only = false }
