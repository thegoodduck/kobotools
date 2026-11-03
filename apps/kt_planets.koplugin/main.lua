-- Planets Tonight: Where Mercury, Venus, Mars, Jupiter and Saturn are in your sky right now, on a colour sky dome
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.planets = function(on_close)
    local K = require("ktkit")
    local rad, deg = math.rad, math.deg
    local function rev(x) return x - math.floor(x / 360) * 360 end
    local EL = {
        { "Mercury", function(d) return 48.3313 + 3.24587E-5 * d, 7.0047 + 5.00E-8 * d, 29.1241 + 1.01444E-5 * d, 0.387098, 0.205635 + 5.59E-10 * d, 168.6562 + 4.0923344368 * d end, K.C.brown },
        { "Venus", function(d) return 76.6799 + 2.46590E-5 * d, 3.3946 + 2.75E-8 * d, 54.8910 + 1.38374E-5 * d, 0.723330, 0.006773 - 1.302E-9 * d, 48.0052 + 1.6021302244 * d end, K.C.yellow },
        { "Mars", function(d) return 49.5574 + 2.11081E-5 * d, 1.8497 - 1.78E-8 * d, 286.5016 + 2.92961E-5 * d, 1.523688, 0.093405 + 2.516E-9 * d, 18.6021 + 0.5240207766 * d end, K.C.red },
        { "Jupiter", function(d) return 100.4542 + 2.76854E-5 * d, 1.3030 - 1.557E-7 * d, 273.8777 + 1.64505E-5 * d, 5.20256, 0.048498 + 4.469E-9 * d, 19.8950 + 0.0830853001 * d end, K.C.orange },
        { "Saturn", function(d) return 113.6634 + 2.38980E-5 * d, 2.4886 - 1.081E-7 * d, 339.3939 + 2.97661E-5 * d, 9.55475, 0.055546 - 9.499E-9 * d, 316.9670 + 0.0334442282 * d end, K.C.lbrown },
    }
    local function kepler(M, e)
        local E = M + deg(e * math.sin(rad(M)) * (1 + e * math.cos(rad(M))))
        for _ = 1, 5 do E = E - (E - deg(e * math.sin(rad(E))) - M) / (1 - e * math.cos(rad(E))) end
        return E
    end
    local function compute(lat, lon)
        local t = os.date("!*t")
        local y, m, D = t.year, t.month, t.day
        local UT = t.hour + t.min / 60
        local d = 367 * y - math.floor(7 * (y + math.floor((m + 9) / 12)) / 4) + math.floor(275 * m / 9) + D - 730530 + UT / 24
        local ecl = 23.4393 - 3.563E-7 * d
        -- Sun
        local ws, es, Ms = 282.9404 + 4.70935E-5 * d, 0.016709 - 1.151E-9 * d, rev(356.0470 + 0.9856002585 * d)
        local Es = kepler(Ms, es)
        local xv, yv = math.cos(rad(Es)) - es, math.sqrt(1 - es * es) * math.sin(rad(Es))
        local vs, rs = deg(math.atan2(yv, xv)), math.sqrt(xv * xv + yv * yv)
        local lonsun = rev(vs + ws)
        local xs, ys = rs * math.cos(rad(lonsun)), rs * math.sin(rad(lonsun))
        local LST = rev(Ms + ws + 180 + UT * 15 + lon)
        local function altaz(xe, ye, ze)
            local RA, Dec = deg(math.atan2(ye, xe)), deg(math.atan2(ze, math.sqrt(xe * xe + ye * ye)))
            local HA = rad(rev(LST - RA))
            local x, yy, z = math.cos(HA) * math.cos(rad(Dec)), math.sin(HA) * math.cos(rad(Dec)), math.sin(rad(Dec))
            local xh = x * math.sin(rad(lat)) - z * math.cos(rad(lat))
            local zh = x * math.cos(rad(lat)) + z * math.sin(rad(lat))
            return deg(math.asin(zh)), rev(deg(math.atan2(yy, xh)) + 180)
        end
        local out = {}
        -- Sun itself
        local se_y, se_z = ys * math.cos(rad(ecl)), ys * math.sin(rad(ecl))
        local salt, saz = altaz(xs, se_y, se_z)
        out[#out + 1] = { name = "Sun", alt = salt, az = saz, col = K.C.yellow, dist = rs }
        for _, p in ipairs(EL) do
            local N, i, w, a, e, M = p[2](d)
            M = rev(M)
            local E = kepler(M, e)
            local px, py = a * (math.cos(rad(E)) - e), a * math.sqrt(1 - e * e) * math.sin(rad(E))
            local v, r = deg(math.atan2(py, px)), math.sqrt(px * px + py * py)
            local xh = r * (math.cos(rad(N)) * math.cos(rad(v + w)) - math.sin(rad(N)) * math.sin(rad(v + w)) * math.cos(rad(i)))
            local yh = r * (math.sin(rad(N)) * math.cos(rad(v + w)) + math.cos(rad(N)) * math.sin(rad(v + w)) * math.cos(rad(i)))
            local zh = r * (math.sin(rad(v + w)) * math.sin(rad(i)))
            local xg, yg, zg = xh + xs, yh + ys, zh
            local xe, ye, ze = xg, yg * math.cos(rad(ecl)) - zg * math.sin(rad(ecl)), yg * math.sin(rad(ecl)) + zg * math.cos(rad(ecl))
            local alt, az = altaz(xe, ye, ze)
            out[#out + 1] = { name = p[1], alt = alt, az = az, col = p[3], dist = math.sqrt(xg * xg + yg * yg + zg * zg) }
        end
        return out
    end
    local function compass(az) return ({ "N", "NE", "E", "SE", "S", "SW", "W", "NW" })[math.floor((az + 22.5) / 45) % 8 + 1] end
    local loc, objs
    local G
    local function paint(bb, x, y, w, h)
        if not objs then K.drawText(bb, "Choose your place", 36, x, y, w, h, K.GRAY) return end
        local R = math.floor(math.min(w, h * 0.62) / 2) - 20
        local cx, cy = x + w / 2, y + R + 30
        local sun = objs[1]
        K.circle(bb, cx, cy, R, sun.alt > 0 and K.C.sky or (sun.alt > -12 and K.C.blue or K.C.navy))
        K.ring(bb, cx, cy, R, K.BLACK, 3)
        K.ring(bb, cx, cy, R * 2 / 3, K.LIGHT, 1); K.ring(bb, cx, cy, R / 3, K.LIGHT, 1)
        for _, l in ipairs({ { "N", 0 }, { "E", 90 }, { "S", 180 }, { "W", 270 } }) do
            local a = rad(l[2])
            K.drawText(bb, l[1], 30, cx + math.sin(a) * (R + 18) - 20, cy - math.cos(a) * (R + 18) - 20, 40, 40, K.BLACK, true)
        end
        for _, o in ipairs(objs) do
            if o.alt > 0 then
                local rr = R * (90 - o.alt) / 90
                local a = rad(o.az)
                local px, py = cx + math.sin(a) * rr, cy - math.cos(a) * rr
                K.disc(bb, px, py, o.name == "Sun" and 22 or 14, o.col, K.BLACK, 2)
                K.drawTextL(bb, o.name, 24, px + 18, py - 14, K.WHITE, true)
            end
        end
        local ly = cy + R + 40
        for i, o in ipairs(objs) do
            local yy = ly + (i - 1) * 46
            if yy > y + h - 40 then break end
            K.circle(bb, x + 24, yy + 18, 12, o.col)
            K.drawTextL(bb, o.name, 28, x + 50, yy, K.BLACK, true)
            K.drawTextL(bb, o.alt > 0 and string.format("up %d° · %s (%d°)", o.alt, compass(o.az), o.az) or string.format("below horizon (%d°)", o.alt), 26, x + 230, yy + 2, o.alt > 0 and K.C.green or K.DARK)
        end
    end
    local function update() if loc then objs = compute(loc.lat, loc.lon); G.set(loc.name .. " · " .. os.date("%H:%M") .. " · centre = overhead"); G.redraw(true) end end
    G = K.game{ title = "Planets Tonight", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() K.location("planets", function(l) loc = l; update() end, true) end }, { text = "Refresh", callback = update },
          { text = "About", callback = function() K.viewer("Planets Tonight", "Positions are computed on the device from orbital elements (accurate to about a degree). The dome shows the whole sky: the edge is the horizon, the centre is straight overhead, north at the top. Venus and Jupiter are the brightest; Mars looks reddish.") end } } } }
    G.set("Loading…"); G.show()
    K.location("planets", function(l) loc = l; update() end)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_planets", is_doc_only = false }
