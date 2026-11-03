-- Strange Attractors: Chaotic Clifford and De Jong attractors: millions of iterations become delicate colour veils
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.attractors = function(on_close)
    local K = require("ktkit")
    local st = K.settings("attractors")
    local s = st:readSetting("s") or { kind = 1, a = -1.4, b = 1.6, c = 1.0, d = 0.7 }
    local KINDS = { "Clifford", "De Jong" }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x08, 0x08, 0x14))
        local cnt = {}
        local px, py = 0.1, 0.1
        local N = 160000
        local sc = math.min(w, h) / (s.kind == 1 and 5.2 or 4.6)
        local cx, cy = w / 2, h / 2
        local maxc = 1
        for i = 1, N do
            local nx, ny
            if s.kind == 1 then nx = math.sin(s.a * py) + s.c * math.cos(s.a * px); ny = math.sin(s.b * px) + s.d * math.cos(s.b * py)
            else nx = math.sin(s.a * py) - math.cos(s.b * px); ny = math.sin(s.c * px) - math.cos(s.d * py) end
            px, py = nx, ny
            if i > 100 then
                local gx, gy = math.floor(cx + px * sc), math.floor(cy + py * sc)
                if gx >= 0 and gx < w and gy >= 0 and gy < h then
                    local k = gy * 4096 + gx
                    local v = (cnt[k] or 0) + 1
                    cnt[k] = v
                    if v > maxc then maxc = v end
                end
            end
        end
        local cache = {}
        local lm = math.log(maxc + 1)
        for k, v in pairs(cnt) do
            local t = math.log(v + 1) / lm
            local q = math.floor(t * 20)
            if not cache[q] then local tt = q / 20; cache[q] = K.rgb(math.floor(60 + 195 * tt), math.floor(30 + 200 * tt * tt), math.floor(160 + 95 * (1 - tt))) end
            K.fill(bb, x + k % 4096, y + math.floor(k / 4096), 2, 2, cache[q])
        end
    end
    local function rnd() K.seed(); s.a, s.b, s.c, s.d = math.random() * 4 - 2, math.random() * 4 - 2, math.random() * 4 - 2, math.random() * 4 - 2; save(); G.set(string.format("%s a=%.2f b=%.2f c=%.2f d=%.2f", KINDS[s.kind], s.a, s.b, s.c, s.d)); G.redraw(true) end
    G = K.game{ title = "Strange Attractors", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "Random", callback = rnd },
          { text = "Type ▶", callback = function() s.kind = s.kind % 2 + 1; save(); G.set(KINDS[s.kind]); G.redraw(true) end },
          { text = "Classic", callback = function() s.a, s.b, s.c, s.d = -1.4, 1.6, 1.0, 0.7; save(); G.redraw(true) end } } } }
    G.set(string.format("%s a=%.2f b=%.2f c=%.2f d=%.2f", KINDS[s.kind], s.a, s.b, s.c, s.d)); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_attractors", is_doc_only = false }
