-- Neon Signs: Type a word and see it as a glowing neon sign on a brick wall, in pink, blue, green or warm white
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.neonsign = function(on_close)
    local K = require("ktkit")
    local st = K.settings("neonsign")
    local s = st:readSetting("s") or { text = "OPEN", col = 1, sub = "late night" }
    local COLS = { { "Pink", { 255, 60, 170 } }, { "Electric blue", { 40, 180, 255 } }, { "Green", { 60, 255, 120 } }, { "Warm white", { 255, 220, 150 } }, { "Orange", { 255, 140, 40 } } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local brick, mortar = K.rgb(0x5A, 0x24, 0x1C), K.rgb(0x2E, 0x14, 0x10)
        K.fill(bb, x, y, w, h, mortar)
        local bw, bh = 120, 46
        for r = 0, math.ceil(h / bh) do for c = -1, math.ceil(w / bw) do
            local off = (r % 2) * bw / 2
            local px, py = x + c * bw + off + 3, y + r * bh + 3
            local cx1, cy1 = math.max(px, x), math.max(py, y)
            local cx2, cy2 = math.min(px + bw - 6, x + w), math.min(py + bh - 6, y + h)
            if cx2 > cx1 and cy2 > cy1 then K.fill(bb, cx1, cy1, cx2 - cx1, cy2 - cy1, brick) end
        end end
        local c = COLS[s.col][2]
        local px = math.min(150, math.floor((w - 60) / math.max(1, #s.text) * 1.5))
        local ty = y + h * 0.35
        -- glow layers: draw the text offset in a ring with progressively lighter colours
        for g = 4, 1, -1 do
            local k = g / 5
            local gc = K.rgb(math.floor(c[1] * (1 - k) + 0x5A * k), math.floor(c[2] * (1 - k) + 0x24 * k), math.floor(c[3] * (1 - k) + 0x1C * k))
            for a = 0, 7 do K.drawText(bb, s.text, px, x + math.cos(a * math.pi / 4) * g * 3, ty + math.sin(a * math.pi / 4) * g * 3, w, px * 1.4, gc, true) end
        end
        K.drawText(bb, s.text, px, x, ty, w, px * 1.4, K.rgb(math.min(255, c[1] + 120), math.min(255, c[2] + 120), math.min(255, c[3] + 120)), true)
        if s.sub ~= "" then
            local sy = ty + px * 1.5
            for a = 0, 7 do K.drawText(bb, s.sub, 40, x + math.cos(a * math.pi / 4) * 3, sy + math.sin(a * math.pi / 4) * 3, w, 60, K.rgb(math.floor(c[1] / 2), math.floor(c[2] / 2), math.floor(c[3] / 2))) end
            K.drawText(bb, s.sub, 40, x, sy, w, 60, K.rgb(255, 255, 255))
        end
    end
    G = K.game{ title = "Neon Signs", color = K.C.pink, paint = paint, on_close = on_close, rows = {
        { { text = "Words…", callback = function() K.form("Neon sign", { { "Main text", s.text }, { "Small line", s.sub } }, function(v) s.text, s.sub = v[1], v[2]; save(); G.redraw(true) end) end },
          { text = "Colour ▶", callback = function() s.col = s.col % #COLS + 1; save(); G.set(COLS[s.col][1]); G.redraw(true) end } } } }
    G.set(COLS[s.col][1]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_neonsign", is_doc_only = false }
