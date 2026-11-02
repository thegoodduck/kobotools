-- Statistics: Mean, median, mode, std-dev, quartiles of a list of numbers
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.statscalc = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "statscalc", title = "Statistics", on_close = on_close,
        inputs = { { key = "t", label = "Numbers (space or comma separated)", default = "4 8 15 16 23 42", multiline = true } },
        compute = function(v)
            local xs = {}
            for n in tostring(v.t or ""):gmatch("%-?%d+%.?%d*") do xs[#xs + 1] = tonumber(n) end
            local n = #xs
            if n == 0 then return "Enter some numbers" end
            table.sort(xs)
            local sum = 0 for _, x in ipairs(xs) do sum = sum + x end
            local mean = sum / n
            local ss = 0 for _, x in ipairs(xs) do ss = ss + (x - mean) ^ 2 end
            local function q(p) local i = (n - 1) * p + 1; local lo = math.floor(i); local fr = i - lo; return xs[lo] + (xs[math.min(n, lo + 1)] - xs[lo]) * fr end
            local cnt, mode, best = {}, nil, 0
            for _, x in ipairs(xs) do cnt[x] = (cnt[x] or 0) + 1; if cnt[x] > best then best, mode = cnt[x], x end end
            return { { "Count", n }, { "Sum", K.fmt(sum) }, { "Mean", K.fmt(mean) }, { "Median", K.fmt(q(0.5)) },
                { "Mode", best > 1 and (K.fmt(mode) .. " (×" .. best .. ")") or "none" }, { "Min / Max", K.fmt(xs[1]) .. " / " .. K.fmt(xs[n]) },
                { "Range", K.fmt(xs[n] - xs[1]) }, { "Q1 / Q3", K.fmt(q(0.25)) .. " / " .. K.fmt(q(0.75)) },
                { "Std dev (pop.)", K.fmt(math.sqrt(ss / n)) }, { "Std dev (sample)", n > 1 and K.fmt(math.sqrt(ss / (n - 1))) or "—" },
                { "Variance (pop.)", K.fmt(ss / n) } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_statscalc", is_doc_only = false }
