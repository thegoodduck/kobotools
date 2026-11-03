-- Fraction Bars: See fractions as coloured bars: compare, add and find equivalents — great for learning
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fractionbars = function(on_close)
    local K = require("ktkit")
    local st = K.settings("fractionbars")
    local s = st:readSetting("s") or { a = 3, b = 4, c = 2, d = 3 }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function gcd(p, q) while q ~= 0 do p, q = q, p % q end return p end
    local function bar(bb, x, y, w, h, n, d, col, label)
        K.drawTextL(bb, label, 30, x, y - 40, K.BLACK, true)
        for i = 0, d - 1 do
            K.rbox(bb, x + i * w / d, y, w / d, h, i < n and col or K.WHITE, K.DARK, 2, 4)
        end
    end
    local function paint(bb, x, y, w, h)
        local bw = w - 80
        bar(bb, x + 40, y + 70, bw, 80, s.a, s.b, K.C.blue, s.a .. "/" .. s.b .. " = " .. K.fmt(s.a / s.b, 3))
        bar(bb, x + 40, y + 230, bw, 80, s.c, s.d, K.C.orange, s.c .. "/" .. s.d .. " = " .. K.fmt(s.c / s.d, 3))
        local num, den = s.a * s.d + s.c * s.b, s.b * s.d
        local g = gcd(num, den)
        num, den = num / g, den / g
        local cmp = s.a * s.d - s.c * s.b
        K.drawText(bb, cmp == 0 and "They are equal" or ((cmp > 0 and (s.a .. "/" .. s.b) or (s.c .. "/" .. s.d)) .. " is bigger"), 30, x, y + 340, w, 44, K.C.purple, true)
        local whole = math.floor(num / den)
        local sumTxt = num .. "/" .. den .. (whole >= 1 and (" = " .. whole .. (num % den > 0 and (" " .. (num % den) .. "/" .. den) or "")) or "")
        -- sum drawn on the lcd grid
        local L = s.b * s.d / gcd(s.b, s.d)
        local na, nc = s.a * L / s.b, s.c * L / s.d
        local units = math.max(L, na + nc)
        K.drawTextL(bb, "Sum: " .. s.a .. "/" .. s.b .. " + " .. s.c .. "/" .. s.d .. " = " .. sumTxt, 28, x + 40, y + 420, K.BLACK, true)
        local per = bw / math.max(units, L)
        for i = 0, units - 1 do
            local col = i < na and K.C.blue or (i < na + nc and K.C.orange or K.WHITE)
            K.rbox(bb, x + 40 + i * per, y + 470, per, 70, col, K.DARK, 1, 2)
        end
        K.fill(bb, x + 40 + L * per - 2, y + 460, 4, 90, K.C.red)
        K.drawText(bb, "red line = one whole · both fractions cut into " .. L .. "ths", 20, x, y + 560, w, 30, K.DARK)
        local eq = {}
        for k = 2, 5 do eq[#eq + 1] = (s.a * k) .. "/" .. (s.b * k) end
        K.drawText(bb, s.a .. "/" .. s.b .. " = " .. table.concat(eq, " = "), 26, x, y + 620, w, 36, K.C.blue)
    end
    G = K.game{ title = "Fraction Bars", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "First…", callback = function() K.form("First fraction", { { "Numerator", s.a, num = true }, { "Denominator (1-24)", s.b, num = true } }, function(v) local a, b = math.floor(tonumber(v[1]) or 1), math.floor(tonumber(v[2]) or 1); if b >= 1 and b <= 24 and a >= 0 and a <= b * 2 then s.a, s.b = a, b; save(); G.redraw(true) end end) end },
          { text = "Second…", callback = function() K.form("Second fraction", { { "Numerator", s.c, num = true }, { "Denominator (1-24)", s.d, num = true } }, function(v) local a, b = math.floor(tonumber(v[1]) or 1), math.floor(tonumber(v[2]) or 1); if b >= 1 and b <= 24 and a >= 0 and a <= b * 2 then s.c, s.d = a, b; save(); G.redraw(true) end end) end },
          { text = "Random", callback = function() K.seed(); s.b, s.d = math.random(2, 8), math.random(2, 8); s.a, s.c = math.random(1, s.b), math.random(1, s.d); save(); G.redraw(true) end } } } }
    G.set("Fractions you can see"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fractionbars", is_doc_only = false }
