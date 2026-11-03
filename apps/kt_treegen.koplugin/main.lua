-- Fractal Trees: Grow recursive trees through the seasons: blossom, summer green, autumn gold, winter snow
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.treegen = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("treegen")
    local season = st:readSetting("season", 1)
    local seed = os.time()
    local SEAS = { "Spring", "Summer", "Autumn", "Winter" }
    local G
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        local sky = ({ K.rgb(0xE6, 0xF4, 0xFF), K.rgb(0xC8, 0xE8, 0xFF), K.rgb(0xFF, 0xEC, 0xD4), K.rgb(0xDC, 0xE2, 0xEC) })[season]
        K.fill(bb, x, y, w, h, sky)
        K.fill(bb, x, y + h - 80, w, 80, season == 4 and K.WHITE or (season == 3 and K.rgb(0xB0, 0x90, 0x50) or K.rgb(0x80, 0xB0, 0x60)))
        local leaves = {}
        local function branch(px, py, len, ang, depth, thick)
            local nx, ny = px + math.cos(ang) * len, py - math.sin(ang) * len
            K.line(bb, px, py, nx, ny, math.max(2, thick), K.rgb(0x5A, 0x3C, 0x22))
            if depth <= 0 or len < 12 then leaves[#leaves + 1] = { nx, ny }; return end
            local n = math.random() < 0.3 and 3 or 2
            for k = 1, n do
                local spread = 0.35 + math.random() * 0.35
                local na = ang + (k - (n + 1) / 2) * spread * 1.4 + (math.random() - 0.5) * 0.3
                branch(nx, ny, len * (0.68 + math.random() * 0.12), na, depth - 1, thick * 0.7)
            end
        end
        branch(x + w / 2, y + h - 70, h * 0.2, math.pi / 2, 9, 34)
        local pal = ({ { K.C.lpink, K.C.pink, K.WHITE }, { K.C.green, K.rgb(0x40, 0x90, 0x30), K.C.lime }, { K.C.orange, K.C.red, K.C.yellow }, { K.WHITE, K.rgb(0xE8, 0xF0, 0xFF), K.WHITE } })[season]
        for _, l in ipairs(leaves) do
            local r = season == 4 and 5 or (6 + math.random() * 8)
            K.circle(bb, l[1] + (math.random() - 0.5) * 10, l[2] + (math.random() - 0.5) * 10, r, pal[math.random(3)])
        end
        if season == 3 then for _ = 1, 40 do K.circle(bb, x + math.random() * w, y + h - 70 + math.random() * 50, 6, pal[math.random(3)]) end end
        if season == 4 then for _ = 1, 160 do K.circle(bb, x + math.random() * w, y + math.random() * (h - 80), 3, K.WHITE) end end
        K.seed()
    end
    G = K.game{ title = "Fractal Trees", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Grow new", callback = function() seed = os.time() + math.random(1, 9999); G.redraw(true) end },
          { text = "Season ▶", callback = function() season = season % 4 + 1; st:saveSetting("season", season); st:flush(); G.set(SEAS[season]); G.redraw(true) end } } } }
    G.set(SEAS[season]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_treegen", is_doc_only = false }
