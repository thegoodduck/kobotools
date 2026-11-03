-- Bike Gearing: Gear inches and speed for every chainring and cog combination, as a colour heat map
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gearing = function(on_close)
    local K = require("ktkit")
    local st = K.settings("gearing")
    local s = st:readSetting("s") or { rings = "50,34", cogs = "11,12,13,14,15,17,19,21,23,25,28", wheel = 700, cad = 90 }
    local G
    local function nums(str) local t = {} for n in str:gmatch("%d+") do t[#t + 1] = tonumber(n) end return t end
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local rings, cogs = nums(s.rings), nums(s.cogs)
        if #rings == 0 or #cogs == 0 then K.drawText(bb, "Enter chainrings and cogs", 30, x, y, w, h, K.GRAY) return end
        local wheelIn = ({ [700] = 26.3, [650] = 25.6, [29] = 29.1, [27] = 27.5, [26] = 26.0, [20] = 20.0 })[s.wheel] or 26.3
        local mn, mx = math.huge, 0
        local gi = {}
        for i, r in ipairs(rings) do gi[i] = {} for j, c in ipairs(cogs) do local v = r / c * wheelIn; gi[i][j] = v; mn = math.min(mn, v); mx = math.max(mx, v) end end
        local cw = math.floor((w - 140) / #cogs)
        local chh = math.floor(math.min(120, (h - 260) / #rings))
        local ox, oy = x + 120, y + 60
        for j, c in ipairs(cogs) do K.drawText(bb, c .. "t", 20, ox + (j - 1) * cw, oy - 40, cw, 34, K.DARK, true) end
        for i, r in ipairs(rings) do
            K.drawText(bb, r .. "t", 24, x + 10, oy + (i - 1) * chh, 100, chh, K.DARK, true)
            for j = 1, #cogs do
                local v = gi[i][j]
                local t = (v - mn) / math.max(1, mx - mn)
                local col = K.rgb(math.floor(40 + 215 * t), math.floor(120 + 80 * (1 - math.abs(t - 0.5) * 2)), math.floor(230 - 200 * t))
                K.box(bb, ox + (j - 1) * cw, oy + (i - 1) * chh, cw, chh, col, K.WHITE, 2)
                K.drawText(bb, K.fmt(v, 0), math.floor(math.min(cw * 0.4, chh * 0.35)), ox + (j - 1) * cw, oy + (i - 1) * chh, cw, chh * 0.6, K.BLACK, true)
                local kmh = v * math.pi * 0.0254 * s.cad * 60 / 1000
                K.drawText(bb, K.fmt(kmh, 0), math.floor(math.min(cw * 0.25, chh * 0.2)), ox + (j - 1) * cw, oy + (i - 1) * chh + chh * 0.55, cw, chh * 0.4, K.DARK)
            end
        end
        local ty = oy + #rings * chh + 30
        K.drawWrapped(bb, string.format("Big number: gear inches (higher = harder). Small number: km/h at %d rpm. Range %s–%s gear inches (%s%% spread).", s.cad, K.fmt(mn, 0), K.fmt(mx, 0), K.fmt((mx / mn - 1) * 100, 0)), 22, x + 20, ty, w - 40, K.DARK)
    end
    G = K.game{ title = "Bike Gearing", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Gears…", callback = function() K.form("Drivetrain", { { "Chainrings (teeth, comma separated)", s.rings }, { "Cassette cogs", s.cogs }, { "Cadence rpm", s.cad, num = true } }, function(v) s.rings, s.cogs, s.cad = v[1], v[2], tonumber(v[3]) or 90; save(); G.redraw(true) end) end },
          { text = "Wheel…", callback = function() local W = { 700, 650, 29, 27, 26, 20 } K.choose("Wheel size", { "700c road", "650b", "29er MTB", "27.5 MTB", "26 MTB", "20 BMX/folding" }, function(i) s.wheel = W[i]; save(); G.redraw(true) end) end },
          { text = "Presets…", callback = function() local P = { { "Road compact", "50,34", "11,12,13,14,15,17,19,21,23,25,28" }, { "Gravel 1×", "40", "10,12,14,16,18,21,24,28,32,36,42" }, { "MTB 1×12", "32", "10,12,14,16,18,21,24,28,33,39,45,51" }, { "Single speed", "46", "16" } }
              local o = {} for i, p in ipairs(P) do o[i] = p[1] end K.choose("Preset", o, function(i) s.rings, s.cogs = P[i][2], P[i][3]; save(); G.redraw(true) end) end } } } }
    G.set("Every gear combination at a glance"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gearing", is_doc_only = false }
