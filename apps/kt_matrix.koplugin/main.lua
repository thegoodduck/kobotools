-- Matrix Calculator: Determinant, inverse, transpose, product, sum and solving linear systems
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.matrix = function(on_close)
    local K = require("ktkit")
    local function parse(s)
        local m = {}
        for row in (s or ""):gmatch("[^;]+") do
            local r = {}
            for v in row:gmatch("[^%s,]+") do local n = tonumber(v); if not n then error("Not a number: " .. v) end r[#r + 1] = n end
            if #r > 0 then m[#m + 1] = r end
        end
        if #m == 0 then error("Matrix is empty") end
        for i = 2, #m do if #m[i] ~= #m[1] then error("Rows have different lengths") end end
        return m
    end
    local function show(m)
        if #m[1] == 1 and #m > 1 then local p = {} for i, r in ipairs(m) do p[i] = K.fmt(r[1], 4) end return "( " .. table.concat(p, ", ") .. " )" end
        local lines = {}
        for _, r in ipairs(m) do local p = {} for j, v in ipairs(r) do p[j] = string.format("%9s", K.fmt(v, 4)) end lines[#lines + 1] = "[" .. table.concat(p, " ") .. " ]" end
        return table.concat(lines, "\n")
    end
    local function det(m)
        local n = #m
        if n ~= #m[1] then error("Determinant needs a square matrix") end
        local a = K.copy(m)
        local d = 1
        for c = 1, n do
            local p = c
            for r = c + 1, n do if math.abs(a[r][c]) > math.abs(a[p][c]) then p = r end end
            if math.abs(a[p][c]) < 1e-12 then return 0 end
            if p ~= c then a[p], a[c] = a[c], a[p]; d = -d end
            d = d * a[c][c]
            for r = c + 1, n do local f = a[r][c] / a[c][c]; for k = c, n do a[r][k] = a[r][k] - f * a[c][k] end end
        end
        return d
    end
    local function solve(m, b) -- gauss-jordan, b may be a matrix
        local n = #m
        if n ~= #m[1] then error("Needs a square matrix A") end
        if #b ~= n then error("B must have as many rows as A") end
        local a = {}
        for r = 1, n do a[r] = {} for c = 1, n do a[r][c] = m[r][c] end for c = 1, #b[1] do a[r][n + c] = b[r][c] end end
        local W = n + #b[1]
        for c = 1, n do
            local p = c
            for r = c + 1, n do if math.abs(a[r][c]) > math.abs(a[p][c]) then p = r end end
            if math.abs(a[p][c]) < 1e-12 then error("Matrix is singular (no unique solution)") end
            a[p], a[c] = a[c], a[p]
            local piv = a[c][c]
            for k = 1, W do a[c][k] = a[c][k] / piv end
            for r = 1, n do if r ~= c then local f = a[r][c]; for k = 1, W do a[r][k] = a[r][k] - f * a[c][k] end end end
        end
        local out = {}
        for r = 1, n do out[r] = {} for c = 1, #b[1] do out[r][c] = a[r][n + c] end end
        return out
    end
    local function identity(n) local I = {} for r = 1, n do I[r] = {} for c = 1, n do I[r][c] = r == c and 1 or 0 end end return I end
    local function mul(a, b)
        if #a[1] ~= #b then error("Columns of A must equal rows of B") end
        local o = {}
        for r = 1, #a do o[r] = {} for c = 1, #b[1] do local s = 0 for k = 1, #b do s = s + a[r][k] * b[k][c] end o[r][c] = s end end
        return o
    end
    K.calcApp{ app = "matrix", title = "Matrix Calculator", on_close = on_close, mono = true, inputs = {
        { key = "a", label = "Matrix A (rows split by ;)", default = "2 1 -1; -3 -1 2; -2 1 2", hint = "e.g. 1 2; 3 4" },
        { key = "b", label = "Matrix B / vector", default = "8; -11; -3", hint = "e.g. 5; 6" },
        { key = "op", label = "Operation", default = "solve A·x = B", choices = { "solve A·x = B", "det(A)", "inverse(A)", "transpose(A)", "A × B", "A + B", "A − B", "A²" } },
    }, compute = function(v)
        local A = parse(v.a)
        local op = v.op
        local res
        if op == "det(A)" then res = K.fmt(det(A), 6)
        elseif op == "inverse(A)" then res = show(solve(A, identity(#A)))
        elseif op == "transpose(A)" then local t = {} for r = 1, #A[1] do t[r] = {} for c = 1, #A do t[r][c] = A[c][r] end end res = show(t)
        elseif op == "A²" then res = show(mul(A, A))
        else
            local B = parse(v.b)
            if op == "solve A·x = B" then res = show(solve(A, B))
            elseif op == "A × B" then res = show(mul(A, B))
            else
                if #A ~= #B or #A[1] ~= #B[1] then error("A and B must be the same size") end
                local o, sg = {}, op == "A + B" and 1 or -1
                for r = 1, #A do o[r] = {} for c = 1, #A[1] do o[r][c] = A[r][c] + sg * B[r][c] end end
                res = show(o)
            end
        end
        local out = { { op, res }, { "A (" .. #A .. "×" .. #A[1] .. ")", show(A) } }
        if #A == #A[1] then out[#out + 1] = { "det(A)", K.fmt(det(A), 6) } end
        return out
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_matrix", is_doc_only = false }
