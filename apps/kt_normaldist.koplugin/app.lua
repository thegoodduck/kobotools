-- Normal Distribution: Bell-curve probabilities, z-scores and percentiles with the area shaded in colour
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local st = K.settings("normaldist")
    local s = st:readSetting("s") or { mu = 100, sd = 15, lo = 85, hi = 115 }
    local G
    local function erf(x)
        local t = 1 / (1 + 0.3275911 * math.abs(x))
        local y = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * math.exp(-x * x)
        return x >= 0 and y or -y
    end
    local function cdf(v) return 0.5 * (1 + erf((v - s.mu) / (s.sd * math.sqrt(2)))) end
    local function paint(bb, x, y, w, h)
        local lo, hi = math.min(s.lo, s.hi), math.max(s.lo, s.hi)
        local p = cdf(hi) - cdf(lo)
        K.drawText(bb, string.format("P(%s ≤ X ≤ %s) = %s%%", K.fmt(lo, 3), K.fmt(hi, 3), K.fmt(p * 100, 3)), 38, x, y + 10, w, 50, K.C.navy, true)
        K.drawText(bb, string.format("z from %s to %s · below %s: %s%% · above %s: %s%%", K.fmt((lo - s.mu) / s.sd, 3), K.fmt((hi - s.mu) / s.sd, 3), K.fmt(lo, 3), K.fmt(cdf(lo) * 100, 2), K.fmt(hi, 3), K.fmt((1 - cdf(hi)) * 100, 2)), 22, x, y + 64, w, 34, K.DARK)
        local cx, cy, cw, ch = x + 30, y + 120, w - 60, h - 260
        local x0, x1 = s.mu - 4 * s.sd, s.mu + 4 * s.sd
        local function px(v) return cx + (v - x0) / (x1 - x0) * cw end
        local peak = 1 / (s.sd * math.sqrt(2 * math.pi))
        local function dens(v) return math.exp(-0.5 * ((v - s.mu) / s.sd) ^ 2) / (s.sd * math.sqrt(2 * math.pi)) end
        local prev
        for i = 0, cw, 2 do
            local v = x0 + i / cw * (x1 - x0)
            local hgt = math.floor(dens(v) / peak * ch)
            local z = math.abs(v - s.mu) / s.sd
            if v >= lo and v <= hi then K.fill(bb, cx + i, cy + ch - hgt, 2, hgt, K.C.lgreen) end
            local col = z <= 1 and K.C.blue or (z <= 2 and K.C.purple or K.C.red)
            if prev then K.line(bb, cx + i - 2, prev, cx + i, cy + ch - hgt, 4, col) end
            prev = cy + ch - hgt
        end
        K.fill(bb, cx, cy + ch, cw, 3, K.BLACK)
        for k = -3, 3 do
            local v = s.mu + k * s.sd
            K.fill(bb, px(v) - 1, cy + ch, 3, 14, K.BLACK)
            K.drawText(bb, K.fmt(v, 2), 20, px(v) - 60, cy + ch + 16, 120, 26, K.BLACK)
            K.drawText(bb, (k == 0 and "μ" or ((k > 0 and "+" or "−") .. math.abs(k) .. "σ")), 18, px(v) - 60, cy + ch + 42, 120, 24, K.DARK)
        end
        for _, v in ipairs({ lo, hi }) do if v >= x0 and v <= x1 then K.fill(bb, px(v) - 2, cy, 4, ch, K.C.green) end end
        K.drawWrapped(bb, "68% of values lie within 1σ (blue), 95% within 2σ (purple), 99.7% within 3σ. Tap the chart to move the nearest bound.", 22, x + 30, y + h - 110, w - 60, K.GRAY)
    end
    local function tap(tx)
        local x0, x1 = s.mu - 4 * s.sd, s.mu + 4 * s.sd
        local v = x0 + (tx - 30) / (G.bw - 60) * (x1 - x0)
        v = math.floor(v * 100 + 0.5) / 100
        if math.abs(v - s.lo) < math.abs(v - s.hi) then s.lo = v else s.hi = v end
        st:saveSetting("s", s); st:flush(); G.redraw()
    end
    local function edit(k, label) K.input(label, "", function(t) local n = typed(t, label); if n and (k ~= "sd" or n > 0) then s[k] = n; st:saveSetting("s", s); st:flush(); G.redraw() end end, tostring(s[k]), true) end
    G = K.game{ title = "Normal Distribution", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Mean μ", callback = function() edit("mu", "Mean") end }, { text = "Std dev σ", callback = function() edit("sd", "Standard deviation") end },
          { text = "From", callback = function() edit("lo", "Lower bound") end }, { text = "To", callback = function() edit("hi", "Upper bound") end } },
        { { text = "IQ (100, 15)", callback = function() s = { mu = 100, sd = 15, lo = 85, hi = 115 }; G.redraw() end }, { text = "Standard (0, 1)", callback = function() s = { mu = 0, sd = 1, lo = -1.96, hi = 1.96 }; G.redraw() end },
          { text = "Height (170, 10)", callback = function() s = { mu = 170, sd = 10, lo = 180, hi = 210 }; G.redraw() end } } } }
    G.set("Bell curve calculator"); G.show()
end
