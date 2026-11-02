-- Equation Solver: Linear, quadratic, cubic equations and 2x2 / 3x3 linear systems
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.solver = function(on_close)
    local K = require("ktkit")
    local function cbrt(x) return x < 0 and -((-x) ^ (1 / 3)) or x ^ (1 / 3) end
    local modes = { "Quadratic ax²+bx+c=0", "Cubic ax³+bx²+cx+d=0", "2×2 system", "3×3 system (12 coefficients)" }
    K.calcApp{ app = "solver", title = "Equation Solver", on_close = on_close,
        inputs = { { key = "mode", label = "Type", default = modes[1], choices = modes },
            { key = "c", label = "Coefficients (space separated)", default = "1 -3 2" } },
        compute = function(v)
            local c = {}
            for n in tostring(v.c or ""):gmatch("%-?%d+%.?%d*e?%-?%d*") do c[#c + 1] = tonumber(n) end
            local out = {}
            if v.mode == modes[1] then
                local a, b, cc = c[1], c[2], c[3]
                if not cc then return "Enter a b c" end
                if a == 0 then return { { "Linear root", K.fmt(-cc / b) } } end
                local D = b * b - 4 * a * cc
                out[1] = { "Discriminant", K.fmt(D) }
                if D >= 0 then
                    out[2] = { "x₁", K.fmt((-b + math.sqrt(D)) / (2 * a)) }; out[3] = { "x₂", K.fmt((-b - math.sqrt(D)) / (2 * a)) }
                else
                    local re, im = -b / (2 * a), math.sqrt(-D) / (2 * a)
                    out[2] = { "x₁", K.fmt(re) .. " + " .. K.fmt(math.abs(im)) .. "i" }; out[3] = { "x₂", K.fmt(re) .. " − " .. K.fmt(math.abs(im)) .. "i" }
                end
                out[4] = { "Vertex", "(" .. K.fmt(-b / (2 * a)) .. ", " .. K.fmt(cc - b * b / (4 * a)) .. ")" }
            elseif v.mode == modes[2] then
                local a, b, cc, d = c[1], c[2], c[3], c[4]
                if not d or a == 0 then return "Enter a b c d (a ≠ 0)" end
                b, cc, d = b / a, cc / a, d / a
                local p = cc - b * b / 3
                local q = 2 * b ^ 3 / 27 - b * cc / 3 + d
                local D = (q / 2) ^ 2 + (p / 3) ^ 3
                local roots = {}
                if D > 1e-12 then
                    roots[1] = cbrt(-q / 2 + math.sqrt(D)) + cbrt(-q / 2 - math.sqrt(D)) - b / 3
                elseif D > -1e-12 then
                    local u = cbrt(-q / 2); roots = { 2 * u - b / 3, -u - b / 3 }
                else
                    local r = math.sqrt(-(p / 3) ^ 3); local phi = math.acos(K.clamp(-q / (2 * r), -1, 1))
                    for k = 0, 2 do roots[#roots + 1] = 2 * cbrt(r) * math.cos((phi + 2 * math.pi * k) / 3) - b / 3 end
                end
                for i, r in ipairs(roots) do out[i] = { "Real root " .. i, K.fmt(r) } end
            elseif v.mode == modes[3] then
                local a, b, e, cc, d, f = c[1], c[2], c[3], c[4], c[5], c[6]
                if not f then return "Enter a b e c d f for ax+by=e, cx+dy=f" end
                local det = a * d - b * cc
                if det == 0 then return "No unique solution (determinant 0)" end
                out = { { "x", K.fmt((e * d - b * f) / det) }, { "y", K.fmt((a * f - e * cc) / det) }, { "Determinant", K.fmt(det) } }
            else
                if #c < 12 then return "Enter 12 numbers: a1 b1 c1 d1 a2 b2 c2 d2 a3 b3 c3 d3" end
                local M = { { c[1], c[2], c[3], c[4] }, { c[5], c[6], c[7], c[8] }, { c[9], c[10], c[11], c[12] } }
                for col = 1, 3 do
                    local piv = col
                    for r = col + 1, 3 do if math.abs(M[r][col]) > math.abs(M[piv][col]) then piv = r end end
                    if math.abs(M[piv][col]) < 1e-12 then return "No unique solution" end
                    M[col], M[piv] = M[piv], M[col]
                    for r = 1, 3 do
                        if r ~= col then
                            local fct = M[r][col] / M[col][col]
                            for k = col, 4 do M[r][k] = M[r][k] - fct * M[col][k] end
                        end
                    end
                end
                out = { { "x", K.fmt(M[1][4] / M[1][1]) }, { "y", K.fmt(M[2][4] / M[2][2]) }, { "z", K.fmt(M[3][4] / M[3][3]) } }
            end
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_solver", is_doc_only = false }
