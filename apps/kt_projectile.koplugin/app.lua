-- Projectile: Plot a throw or launch: range, height and flight time on Earth, the Moon, Mars or Jupiter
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
    local st = K.settings("projectile")
    local s = st:readSetting("s") or { v = 25, ang = 45, h0 = 0, planet = 1 }
    local PL = { { "Earth", 9.81, K.C.blue }, { "Moon", 1.62, K.GRAY }, { "Mars", 3.71, K.C.red }, { "Jupiter", 24.79, K.C.orange }, { "Venus", 8.87, K.C.yellow } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function calc(v, angd, h0, g)
        local a = math.rad(angd)
        local vx, vy = v * math.cos(a), v * math.sin(a)
        local t = (vy + math.sqrt(vy * vy + 2 * g * h0)) / g
        return vx * t, h0 + vy * vy / (2 * g), t, vx, vy
    end
    local function paint(bb, x, y, w, h)
        local g = PL[s.planet][2]
        local range, maxh, t = calc(s.v, s.ang, s.h0, g)
        local maxR, maxH = range, maxh
        local others = { 15, 30, 45, 60, 75 }
        for _, a in ipairs(others) do local r2, h2 = calc(s.v, a, s.h0, g); maxR = math.max(maxR, r2); maxH = math.max(maxH, h2) end
        local px0, py0, pw, ph = x + 70, y + h * 0.62, w - 110, h * 0.55
        local sc = math.min(pw / math.max(1, maxR), ph / math.max(1, maxH))
        K.fill(bb, x, y, w, h, K.rgb(0xEC, 0xF4, 0xFF))
        K.fill(bb, x, py0, w, h - (py0 - y), PL[s.planet][1] == "Earth" and K.rgb(0x90, 0xC8, 0x70) or (PL[s.planet][1] == "Mars" and K.rgb(0xD0, 0x80, 0x60) or K.rgb(0xC8, 0xC0, 0xB8)))
        local function traj(a, col, th)
            local _, _, tt, vx, vy = calc(s.v, a, s.h0, g)
            local prev
            for i = 0, 60 do
                local ti = tt * i / 60
                local X, Y = vx * ti, s.h0 + vy * ti - 0.5 * g * ti * ti
                local qx, qy = px0 + X * sc, py0 - Y * sc
                if prev then K.line(bb, prev[1], prev[2], qx, qy, th, col) end
                prev = { qx, qy }
            end
        end
        for _, a in ipairs(others) do if a ~= s.ang then traj(a, K.LIGHT, 2) end end
        traj(s.ang, PL[s.planet][3], 6)
        if s.h0 > 0 then K.fill(bb, px0 - 20, py0 - s.h0 * sc, 20, s.h0 * sc, K.C.brown) end
        K.circle(bb, px0 + range * sc, py0, 10, K.C.red)
        local _, mh, _, vx, vy = calc(s.v, s.ang, s.h0, g)
        K.circle(bb, px0 + vx * (vy / g) * sc, py0 - mh * sc, 8, K.C.purple)
        local ty = py0 + 20
        K.drawTextL(bb, string.format("%s · g = %s m/s² · speed %s m/s at %s°%s", PL[s.planet][1], K.fmt(g, 2), K.fmt(s.v, 1), K.fmt(s.ang, 0), s.h0 > 0 and (" from " .. K.fmt(s.h0, 1) .. " m") or ""), 26, x + 20, ty, K.BLACK, true)
        K.drawTextL(bb, string.format("Range %s m   ·   peak height %s m   ·   flight time %s s", K.fmt(range, 1), K.fmt(maxh, 1), K.fmt(t, 2)), 28, x + 20, ty + 44, PL[s.planet][3], true)
        K.drawWrapped(bb, "Grey curves show the same throw at 15°, 30°, 45°, 60° and 75°. From ground level, 45° goes farthest, and complementary angles (30° and 60°) land in the same place. Air resistance is ignored.", 22, x + 20, ty + 100, w - 40, K.DARK)
    end
    G = K.game{ title = "Projectile", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Angle −5", callback = function() s.ang = math.max(5, s.ang - 5); save(); G.redraw() end }, { text = "Angle +5", callback = function() s.ang = math.min(85, s.ang + 5); save(); G.redraw() end },
          { text = "Speed…", callback = function() K.input("Launch speed (m/s)", "a good throw is ~25", function(t) local v = typed(t, "Launch speed (m/s)"); if v and v > 0 then s.v = v; save(); G.redraw() end end, tostring(s.v), true) end },
          { text = "Height…", callback = function() K.input("Launch height (m)", "0 = ground", function(t) local v = typed(t, "Launch height (m)"); if v and v >= 0 then s.h0 = v; save(); G.redraw() end end, tostring(s.h0), true) end } },
        { { text = "Planet…", callback = function() local o = {} for i, p in ipairs(PL) do o[i] = p[1] .. " (" .. p[2] .. " m/s²)" end K.choose("Gravity", o, function(i) s.planet = i; save(); G.redraw(true) end) end } } } }
    G.set("Ideal projectile motion"); G.show()
end
