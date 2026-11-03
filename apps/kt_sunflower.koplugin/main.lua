-- Sunflower Spirals: Phyllotaxis: seeds placed at the golden angle form spirals; change the angle and watch them twist
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sunflower = function(on_close)
    local K = require("ktkit")
    local st = K.settings("sunflower")
    local s = st:readSetting("s") or { angle = 137.508, n = 700, pal = 1 }
    local PAL = { { "Sunflower" }, { "Rainbow" }, { "Ocean" }, { "Fibonacci arms" } }
    local G
    local function col(i, n, r)
        if s.pal == 1 then
            local t = i / n
            return t < 0.55 and K.rgb(math.floor(90 + 60 * t), math.floor(50 + 30 * t), 20) or (t < 0.62 and K.C.orange or K.C.yellow)
        elseif s.pal == 2 then return K.SEQ[i % 12 + 1]
        elseif s.pal == 3 then local t = i / n; return K.rgb(math.floor(20 + 40 * t), math.floor(80 + 120 * t), math.floor(150 + 100 * t))
        else
            if i % 21 == 0 then return K.C.red elseif i % 13 == 0 then return K.C.blue elseif i % 8 == 0 then return K.C.green end
            return K.LIGHT
        end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, s.pal == 3 and K.rgb(0xF0, 0xF8, 0xFF) or K.WHITE)
        local cx, cy = x + w / 2, y + h / 2
        local maxr = math.min(w, h) / 2 - 20
        local c = maxr / math.sqrt(s.n)
        local a = math.rad(s.angle)
        for i = 1, s.n do
            local r = c * math.sqrt(i)
            local t = i * a
            local dot = math.max(3, c * 0.48 * (0.6 + 0.4 * i / s.n))
            K.circle(bb, cx + r * math.cos(t), cy + r * math.sin(t), dot, col(i, s.n, r))
        end
        K.drawTextL(bb, string.format("angle %.3f°  ·  %d seeds", s.angle, s.n), 26, x + 16, y + h - 40, K.DARK, true)
    end
    local function set(k, v) s[k] = v; st:saveSetting("s", s); st:flush(); G.redraw(true) end
    G = K.game{ title = "Sunflower Spirals", color = K.C.yellow, paint = paint, on_close = on_close, rows = {
        { { text = "−1°", callback = function() set("angle", s.angle - 1) end }, { text = "−0.1°", callback = function() set("angle", s.angle - 0.1) end },
          { text = "Golden", callback = function() set("angle", 137.508) end }, { text = "+0.1°", callback = function() set("angle", s.angle + 0.1) end }, { text = "+1°", callback = function() set("angle", s.angle + 1) end } },
        { { text = "Seeds −", callback = function() set("n", math.max(100, s.n - 150)) end }, { text = "Seeds +", callback = function() set("n", math.min(2000, s.n + 150)) end },
          { text = "Angle…", callback = function() K.input("Divergence angle (degrees)", "137.508 is golden", function(t) local v = tonumber(t); if v then set("angle", v) end end, tostring(s.angle), true) end },
          { text = "Colours…", callback = function() local o = {} for i, q in ipairs(PAL) do o[i] = q[1] end K.choose("Colours", o, function(i) set("pal", i) end) end } } } }
    G.set("The golden angle (137.5°) packs seeds with no gaps"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sunflower", is_doc_only = false }
