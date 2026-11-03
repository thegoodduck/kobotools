-- Asteroid Flybys: Asteroids passing close to Earth in the next 60 days, by distance and size (NASA JPL)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.asteroids = function(on_close)
    local K = require("ktkit")
    local rows
    local G
    local LD = 0.00256955529
    local function size(hm) local d = 1329 / math.sqrt(0.14) * 10 ^ (-hm / 5); return d * 1000 end -- metres
    local function load()
        K.work("Asking JPL…", function() return K.getJSON("https://ssd-api.jpl.nasa.gov/cad.api?dist-max=0.05&date-min=now&date-max=%2B60&sort=date&diameter=true") end, function(d)
            if not d or not d.data then K.info("Could not reach NASA JPL.") return end
            local f = {}
            for i, n in ipairs(d.fields) do f[n] = i end
            rows = {}
            for _, r in ipairs(d.data) do
                rows[#rows + 1] = { name = r[f.des], date = r[f.cd], dist = tonumber(r[f.dist]) / LD, v = tonumber(r[f.v_rel]), h = tonumber(r[f.h]) }
            end
            G.set(#rows .. " close approaches within 19 lunar distances, next 60 days"); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not rows then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        if #rows == 0 then K.drawText(bb, "No close approaches listed", 30, x, y, w, h, K.GRAY) return end
        K.circle(bb, x + 40, y + 40, 26, K.C.blue); K.drawTextL(bb, "Earth", 22, x + 20, y + 72, K.C.blue, true)
        local maxd = 20
        local rh = math.floor(math.min(70, (h - 140) / math.min(#rows, 16)))
        local px0, pw = x + 90, w - 120
        local ldx = px0 + pw / maxd
        K.fill(bb, ldx, y + 10, 2, h - 60, K.LIGHT); K.drawTextL(bb, "Moon's distance", 18, ldx + 6, y + 10, K.DARK)
        for i = 1, math.min(#rows, 16) do
            local r = rows[i]
            local yy = y + 110 + (i - 1) * rh
            local m = r.h and size(r.h) or 30
            local col = m > 140 and K.C.red or (m > 50 and K.C.orange or (m > 20 and K.C.yellow or K.C.green))
            local ax = px0 + math.min(1, r.dist / maxd) * pw
            local ty = yy + rh - 14
            K.fill(bb, px0, ty, ax - px0, 2, K.LIGHT)
            K.circle(bb, ax, ty, math.max(5, math.min(rh * 0.22, 3 + math.log10(math.max(1, m)) * 4)), col)
            K.drawTextL(bb, string.format("%s  ·  %s  ·  %s LD  ·  ~%s m  ·  %s km/s", r.name, r.date:sub(1, 11), K.fmt(r.dist, 1), K.fmt(m, 0), K.fmt(r.v or 0, 1)), 20, px0, yy, K.BLACK)
        end
        K.drawWrapped(bb, "LD = lunar distance (384,400 km). Sizes are estimated from brightness. Colours: green < 20 m, yellow < 50 m, orange < 140 m, red = potentially hazardous size. None of these will hit Earth.", 18, x + 20, y + h - 70, w - 40, K.DARK)
    end
    G = K.game{ title = "Asteroid Flybys", color = K.C.brown, paint = paint, on_close = on_close, rows = {
        { { text = "Refresh", callback = load }, { text = "Full list", callback = function()
            if not rows then return end
            local t = {}
            for _, r in ipairs(rows) do t[#t + 1] = string.format("%s  %s  %s LD  ~%s m", r.date, r.name, K.fmt(r.dist, 2), r.h and K.fmt(size(r.h), 0) or "?") end
            K.viewer("Close approaches", table.concat(t, "\n"), { mono = true, font_size = 22 })
        end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_asteroids", is_doc_only = false }
