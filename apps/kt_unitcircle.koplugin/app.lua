-- Unit Circle: Explore sine, cosine and tangent: tap an angle on the circle and see the values and waves in colour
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
    local st = K.settings("unitcircle")
    local ang = st:readSetting("ang", 30)
    local G
    local EXACT = { [0] = { "0", "1", "0" }, [30] = { "1/2", "√3/2", "√3/3" }, [45] = { "√2/2", "√2/2", "1" }, [60] = { "√3/2", "1/2", "√3" }, [90] = { "1", "0", "undefined" },
        [120] = { "√3/2", "−1/2", "−√3" }, [135] = { "√2/2", "−√2/2", "−1" }, [150] = { "1/2", "−√3/2", "−√3/3" }, [180] = { "0", "−1", "0" }, [210] = { "−1/2", "−√3/2", "√3/3" },
        [225] = { "−√2/2", "−√2/2", "1" }, [240] = { "−√3/2", "−1/2", "√3" }, [270] = { "−1", "0", "undefined" }, [300] = { "−√3/2", "1/2", "−√3" }, [315] = { "−√2/2", "√2/2", "−1" }, [330] = { "−1/2", "√3/2", "−√3/3" } }
    local function save() st:saveSetting("ang", ang); st:flush() end
    local function geom(w, h) local R = math.floor(math.min(w * 0.36, h * 0.28)); return w / 2, 40 + R + 20, R end
    local function paint(bb, x, y, w, h)
        local cx, cy, R = geom(w, h)
        cx, cy = x + cx, y + cy
        local a = math.rad(ang)
        local s, c = math.sin(a), math.cos(a)
        K.fill(bb, cx - R - 30, cy, 2 * R + 60, 2, K.GRAY); K.fill(bb, cx, cy - R - 30, 2, 2 * R + 60, K.GRAY)
        K.ring(bb, cx, cy, R, K.DARK, 3)
        for d = 0, 345, 15 do
            local t = math.rad(d)
            local big = d % 90 == 0 or d % 30 == 0 or d % 45 == 0
            K.circle(bb, cx + R * math.cos(t), cy - R * math.sin(t), big and 6 or 3, K.DARK)
        end
        local px, py = cx + R * c, cy - R * s
        K.line(bb, cx, cy, px, py, 4, K.BLACK)
        K.line(bb, px, cy, px, py, 7, K.C.red)          -- sine
        K.line(bb, cx, cy, px, cy, 7, K.C.blue)         -- cosine
        if math.abs(c) > 0.05 then
            local ty = cy - R * s / c
            if math.abs(ty - cy) < R * 2.2 then K.line(bb, cx + R * (c >= 0 and 1 or -1), cy, cx + R * (c >= 0 and 1 or -1), cy - R * math.tan(a) * (c >= 0 and 1 or -1), 5, K.C.green) end
        end
        K.circle(bb, px, py, 12, K.C.purple)
        -- angle arc
        for d = 0, ang % 360, 3 do local t = math.rad(d); K.circle(bb, cx + 50 * math.cos(t), cy - 50 * math.sin(t), 3, K.C.orange) end
        local ex = EXACT[ang % 360]
        local ty = cy + R + 40
        K.drawTextL(bb, string.format("θ = %d°  =  %s rad", ang, K.fmt(a, 4)), 32, x + 30, ty, K.BLACK, true)
        K.drawTextL(bb, "sin θ = " .. K.fmt(s, 4) .. (ex and ("  =  " .. ex[1]) or ""), 30, x + 30, ty + 46, K.C.red, true)
        K.drawTextL(bb, "cos θ = " .. K.fmt(c, 4) .. (ex and ("  =  " .. ex[2]) or ""), 30, x + 30, ty + 88, K.C.blue, true)
        K.drawTextL(bb, "tan θ = " .. (math.abs(c) < 1e-9 and "undefined" or K.fmt(s / c, 4)) .. (ex and ("  =  " .. ex[3]) or ""), 30, x + 30, ty + 130, K.C.green, true)
        -- waves
        local wy, wh = ty + 180, math.max(80, h - (ty - y) - 200)
        local mid = wy + wh / 2
        K.fill(bb, x + 30, mid, w - 60, 2, K.LIGHT)
        local ps, pc
        for i = 0, w - 60, 3 do
            local t = i / (w - 60) * 2 * math.pi
            local ys, yc = mid - math.sin(t) * wh * 0.45, mid - math.cos(t) * wh * 0.45
            if ps then K.line(bb, x + 30 + i - 3, ps, x + 30 + i, ys, 3, K.C.red); K.line(bb, x + 30 + i - 3, pc, x + 30 + i, yc, 3, K.C.blue) end
            ps, pc = ys, yc
        end
        local mx = x + 30 + ((ang % 360) / 360) * (w - 60)
        K.fill(bb, mx - 1, wy, 3, wh, K.C.purple)
    end
    local function tap(tx, ty)
        local cx, cy = geom(G.bw, G.bh)
        ang = math.floor((math.deg(math.atan2(cy - ty, tx - cx)) + 360) % 360 + 0.5)
        for _, d in ipairs({ 0, 30, 45, 60, 90, 120, 135, 150, 180, 210, 225, 240, 270, 300, 315, 330, 360 }) do if math.abs(ang - d) <= 3 then ang = d % 360 end end
        save(); G.redraw()
    end
    G = K.game{ title = "Unit Circle", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "−15°", callback = function() ang = (ang - 15) % 360; save(); G.redraw() end }, { text = "−1°", callback = function() ang = (ang - 1) % 360; save(); G.redraw() end },
          { text = "+1°", callback = function() ang = (ang + 1) % 360; save(); G.redraw() end }, { text = "+15°", callback = function() ang = (ang + 15) % 360; save(); G.redraw() end },
          { text = "Angle…", callback = function() K.input("Angle in degrees", "", function(t) local v = typed(t, "Angle in degrees"); if v then ang = math.floor(v) % 360; save(); G.redraw() end end, tostring(ang), true) end } } } }
    G.set("Tap the circle to choose an angle (snaps to special angles)"); G.show()
end
