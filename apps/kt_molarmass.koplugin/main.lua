-- Molar Mass: Molar mass of any chemical formula (H2O, Ca(OH)2, C6H12O6) with mass percentages
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.molarmass = function(on_close)
    local K = require("ktkit")
    local AW = { H = 1.008, He = 4.0026, Li = 6.94, Be = 9.0122, B = 10.81, C = 12.011, N = 14.007, O = 15.999, F = 18.998, Ne = 20.180, Na = 22.990, Mg = 24.305, Al = 26.982, Si = 28.085, P = 30.974, S = 32.06, Cl = 35.45, Ar = 39.948,
        K = 39.098, Ca = 40.078, Sc = 44.956, Ti = 47.867, V = 50.942, Cr = 51.996, Mn = 54.938, Fe = 55.845, Co = 58.933, Ni = 58.693, Cu = 63.546, Zn = 65.38, Ga = 69.723, Ge = 72.630, As = 74.922, Se = 78.971, Br = 79.904, Kr = 83.798,
        Rb = 85.468, Sr = 87.62, Y = 88.906, Zr = 91.224, Nb = 92.906, Mo = 95.95, Ag = 107.87, Cd = 112.41, In = 114.82, Sn = 118.71, Sb = 121.76, Te = 127.60, I = 126.90, Xe = 131.29, Cs = 132.91, Ba = 137.33, La = 138.91, Ce = 140.12,
        W = 183.84, Pt = 195.08, Au = 196.97, Hg = 200.59, Pb = 207.2, Bi = 208.98, U = 238.03, Ra = 226, Rn = 222 }
    local function parse(f)
        local pos = 1
        local function group()
            local counts = {}
            while pos <= #f do
                local ch = f:sub(pos, pos)
                if ch == "(" or ch == "[" then
                    pos = pos + 1
                    local inner = group()
                    local n = f:match("^%d+", pos)
                    if n then pos = pos + #n end
                    for e, c in pairs(inner) do counts[e] = (counts[e] or 0) + c * (tonumber(n) or 1) end
                elseif ch == ")" or ch == "]" then pos = pos + 1; return counts
                elseif ch == "." or ch == "·" or ch == "*" then
                    pos = pos + 1
                    local n = f:match("^%d+", pos)
                    if n then pos = pos + #n end
                    local rest = group()
                    for e, c in pairs(rest) do counts[e] = (counts[e] or 0) + c * (tonumber(n) or 1) end
                else
                    local el = f:match("^%u%l?", pos)
                    if not el then error("Can't read '" .. f:sub(pos) .. "'") end
                    if not AW[el] then error("Unknown element " .. el) end
                    pos = pos + #el
                    local n = f:match("^%d+", pos)
                    if n then pos = pos + #n end
                    counts[el] = (counts[el] or 0) + (tonumber(n) or 1)
                end
            end
            return counts
        end
        return group()
    end
    K.calcApp{ app = "molarmass", title = "Molar Mass", on_close = on_close, inputs = {
        { key = "f", label = "Formula", default = "C6H12O6", hint = "case matters: Co is cobalt, CO is carbon monoxide" },
        { key = "g", label = "Grams (for moles)", default = 10, num = true },
    }, compute = function(v)
        local f = tostring(v.f):gsub("%s", "")
        local counts = parse(f)
        local total = 0
        local els = {}
        for e, c in pairs(counts) do total = total + AW[e] * c; els[#els + 1] = e end
        table.sort(els, function(a, b) return AW[a] * counts[a] > AW[b] * counts[b] end)
        local out = { { "Molar mass", K.fmt(total, 3) .. " g/mol" }, { v.g .. " g is", K.fmt(v.g / total, 4) .. " mol = " .. K.fmt(v.g / total * 6.02214076e23, 4) .. " molecules" } }
        for _, e in ipairs(els) do
            local m = AW[e] * counts[e]
            out[#out + 1] = { e .. " × " .. counts[e], string.format("%s g/mol · %s%%", K.fmt(m, 3), K.fmt(m / total * 100, 2)) }
        end
        return out
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_molarmass", is_doc_only = false }
