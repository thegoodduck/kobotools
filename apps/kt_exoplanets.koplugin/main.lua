-- Exoplanets: Explore 5,000+ planets around other stars: colour chart by discovery method, nearest, Earth-like
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.exoplanets = function(on_close)
    local K = require("ktkit")
    local data, view
    local G
    local METHOD = { ["Transit"] = K.C.blue, ["Radial Velocity"] = K.C.red, ["Microlensing"] = K.C.green, ["Imaging"] = K.C.purple, ["Transit Timing Variations"] = K.C.orange }
    local function q(sql) return "https://exoplanetarchive.ipac.caltech.edu/TAP/sync?format=json&query=" .. K.urlencode(sql) end
    local function load()
        K.work("Downloading the exoplanet catalogue…", function()
            return K.getJSON(q("select pl_name,hostname,pl_rade,pl_orbper,sy_dist,disc_year,discoverymethod,pl_eqt from pscomppars where pl_rade is not null and pl_orbper is not null"))
        end, function(d)
            if type(d) ~= "table" or #d == 0 then K.info("Could not reach the NASA Exoplanet Archive.") return end
            data = d
            G.set(#data .. " planets with known size and orbit"); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not data then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local px0, py0, pw, ph = x + 70, y + 20, w - 100, h - 220
        K.box(bb, px0, py0, pw, ph, K.WHITE, K.GRAY, 2)
        local function sx(p) return px0 + (math.log10(p) + 1) / 6 * pw end -- 0.1 .. 100000 days
        local function sy(r) return py0 + ph - (math.log10(r) + 0.5) / 2.3 * ph end -- 0.3 .. 60 Earth radii
        for _, t in ipairs({ { 1, "1 d" }, { 10, "10 d" }, { 365, "1 yr" }, { 3650, "10 yr" } }) do
            local xx = sx(t[1]); K.fill(bb, xx, py0, 1, ph, K.LIGHT); K.drawText(bb, t[2], 18, xx - 40, py0 + ph + 4, 80, 24, K.DARK)
        end
        for _, t in ipairs({ { 1, "Earth" }, { 3.9, "Neptune" }, { 11.2, "Jupiter" } }) do
            local yy = sy(t[1]); K.fill(bb, px0, yy, pw, 1, K.LIGHT); K.drawTextL(bb, t[2], 18, px0 + 6, yy - 22, K.DARK)
        end
        for _, p in ipairs(data) do
            local per, rad = tonumber(p.pl_orbper), tonumber(p.pl_rade)
            if per and rad and per > 0.1 and per < 1e5 and rad > 0.3 and rad < 60 then
                local col = METHOD[p.discoverymethod] or K.GRAY
                K.fill(bb, sx(per) - 2, sy(rad) - 2, 5, 5, col)
            end
        end
        K.circle(bb, sx(365.25), sy(1), 10, K.C.cyan); K.drawTextL(bb, "Earth", 20, sx(365.25) + 12, sy(1) - 12, K.C.cyan, true)
        K.circle(bb, sx(4333), sy(11.2), 10, K.C.orange); K.drawTextL(bb, "Jupiter", 20, sx(4333) + 12, sy(11.2) - 12, K.C.orange, true)
        local ly = py0 + ph + 36
        local lx = x + 20
        for _, m in ipairs({ "Transit", "Radial Velocity", "Microlensing", "Imaging" }) do
            K.rrect(bb, lx, ly + 4, 22, 22, METHOD[m], 4); K.drawTextL(bb, m, 20, lx + 28, ly, K.BLACK)
            lx = lx + K.textWidth(m, 20) + 60
        end
        K.drawWrapped(bb, "Each dot is a planet: orbit length across, size up. Transits find big close-in planets; radial velocity finds heavy ones; microlensing reaches far orbits.", 20, x + 20, ly + 40, w - 40, K.DARK)
    end
    local function listOf(title, filter, sort, fmt)
        if not data then return end
        local rows = {}
        for _, p in ipairs(data) do if filter(p) then rows[#rows + 1] = p end end
        table.sort(rows, sort)
        local items = {}
        for i = 1, math.min(80, #rows) do
            local p = rows[i]
            items[#items + 1] = { text = p.pl_name or "?", mandatory = fmt(p), callback = function()
                K.viewer(p.pl_name or "Planet", string.format("Star: %s\nDistance: %s light-years\nSize: %s × Earth\nOrbit: %s days\nTemperature: %s K\nDiscovered: %s by %s",
                    p.hostname or "?", p.sy_dist and K.fmt(tonumber(p.sy_dist) * 3.2616, 1) or "?", K.fmt(tonumber(p.pl_rade) or 0, 2), K.fmt(tonumber(p.pl_orbper) or 0, 2), p.pl_eqt and K.fmt(tonumber(p.pl_eqt), 0) or "?", tostring(p.disc_year or "?"), p.discoverymethod or "?"), { font_size = 28 })
            end }
        end
        K.menu{ title = title .. " (" .. #rows .. ")", items = items }
    end
    G = K.game{ title = "Exoplanets", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Nearest", callback = function() listOf("Nearest planets", function(p) return tonumber(p.sy_dist) end, function(a, b) return tonumber(a.sy_dist) < tonumber(b.sy_dist) end, function(p) return K.fmt(tonumber(p.sy_dist) * 3.2616, 1) .. " ly" end) end },
          { text = "Earth-sized", callback = function() listOf("Earth-sized planets", function(p) local r = tonumber(p.pl_rade); return r and r > 0.8 and r < 1.25 end, function(a, b) return (tonumber(a.sy_dist) or 1e9) < (tonumber(b.sy_dist) or 1e9) end, function(p) return K.fmt(tonumber(p.pl_rade), 2) .. " R⊕" end) end },
          { text = "Temperate", callback = function() listOf("Temperate planets (200–320 K)", function(p) local t = tonumber(p.pl_eqt); return t and t >= 200 and t <= 320 end, function(a, b) return (tonumber(a.pl_rade) or 99) < (tonumber(b.pl_rade) or 99) end, function(p) return K.fmt(tonumber(p.pl_eqt), 0) .. " K, " .. K.fmt(tonumber(p.pl_rade), 1) .. " R⊕" end) end },
          { text = "Newest", callback = function() listOf("Newest discoveries", function(p) return tonumber(p.disc_year) end, function(a, b) return tonumber(a.disc_year) > tonumber(b.disc_year) end, function(p) return tostring(p.disc_year) end) end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_exoplanets", is_doc_only = false }
