-- Galaxy Generator: Spiral galaxies of thousands of coloured stars: choose arms, twist and colour, each one unique
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.galaxy = function(on_close)
    local K = require("ktkit")
    local st = K.settings("galaxy")
    local s = st:readSetting("s") or { arms = 3, twist = 3, stars = 3000 }
    local seed = os.time()
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        K.fill(bb, x, y, w, h, K.rgb(0x04, 0x04, 0x10))
        for _ = 1, 200 do K.fill(bb, x + math.random() * w, y + math.random() * h, 2, 2, K.rgb(120, 120, 150)) end
        local cx, cy = x + w / 2, y + h / 2
        local R = math.min(w, h) * 0.46
        local tilt = 0.55 + math.random() * 0.4
        local rot = math.random() * math.pi
        for i = 1, s.stars do
            local arm = i % s.arms
            local r = math.random() ^ 1.6
            local a = arm * 2 * math.pi / s.arms + r * s.twist * 2 + (math.random() - 0.5) * (0.9 - r * 0.5)
            local sx, sy = math.cos(a) * r * R, math.sin(a) * r * R
            local px = sx * math.cos(rot) - sy * math.sin(rot)
            local py = (sx * math.sin(rot) + sy * math.cos(rot)) * tilt
            local col
            if r < 0.15 then col = K.rgb(255, 230, 160) elseif math.random() < 0.08 then col = K.rgb(255, 120, 160) elseif r > 0.6 then col = K.rgb(140, 180, 255) else col = K.rgb(220, 220, 255) end
            local sz = r < 0.1 and 4 or (math.random() < 0.05 and 4 or 2)
            K.fill(bb, cx + px, cy + py, sz, sz, col)
        end
        K.circle(bb, cx, cy, R * 0.06, K.rgb(255, 240, 200))
        K.seed()
    end
    local function set(k, v) s[k] = v; save(); G.set(string.format("%d arms · twist %d · %d stars", s.arms, s.twist, s.stars)); G.redraw(true) end
    G = K.game{ title = "Galaxy Generator", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "New galaxy", callback = function() seed = os.time() + math.random(1, 99999); G.redraw(true) end },
          { text = "Arms", callback = function() set("arms", s.arms % 6 + 1) end },
          { text = "Twist", callback = function() set("twist", s.twist % 6 + 1) end },
          { text = "Stars", callback = function() set("stars", s.stars >= 6000 and 1500 or s.stars + 1500) end } } } }
    G.set(string.format("%d arms · twist %d · %d stars", s.arms, s.twist, s.stars)); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_galaxy", is_doc_only = false }
