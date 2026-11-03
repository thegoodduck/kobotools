-- City Skyline: Generate night-time city skylines with lit windows, a moon and a colourful dusk sky
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.skyline = function(on_close)
    local K = require("ktkit")
    local st = K.settings("skyline")
    local seed = st:readSetting("seed") or os.time()
    local mood = st:readSetting("mood", 1)
    local MOODS = { { "Dusk", { 40, 30, 90 }, { 240, 120, 90 } }, { "Midnight", { 5, 10, 35 }, { 30, 40, 100 } }, { "Sunrise", { 120, 170, 230 }, { 255, 190, 120 } }, { "Neon", { 30, 0, 50 }, { 200, 30, 140 } } }
    local G
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        local m = MOODS[mood]
        local band = 6
        for py = 0, h - 1, band do
            local t = py / h
            K.fill(bb, x, y + py, w, band, K.rgb(math.floor(m[2][1] + (m[3][1] - m[2][1]) * t), math.floor(m[2][2] + (m[3][2] - m[2][2]) * t), math.floor(m[2][3] + (m[3][3] - m[2][3]) * t)))
        end
        if mood ~= 3 then for _ = 1, 80 do K.fill(bb, x + math.random(0, w), y + math.random(0, h * 0.45), 2, 2, K.WHITE) end end
        local mx, my = x + math.random(w * 0.6, w * 0.85), y + math.random(h * 0.08, h * 0.2)
        K.circle(bb, mx, my, 50, mood == 3 and K.C.yellow or K.rgb(0xF8, 0xF0, 0xD0))
        -- three layers of buildings, far to near
        local layers = { { 0.55, K.rgb(70, 60, 110), 0.25 }, { 0.42, K.rgb(40, 35, 70), 0.45 }, { 0.3, K.rgb(15, 15, 30), 0.7 } }
        for li, L in ipairs(layers) do
            local bx = x - math.random(0, 40)
            while bx < x + w do
                local bw = math.random(50, 130)
                local bh = math.floor(h * (L[1] + math.random() * L[1] * 0.8))
                if math.random() < 0.15 then bh = math.floor(bh * 1.4) end
                bh = math.min(bh, math.floor(h * 0.82))
                local top = y + h - bh
                K.fill(bb, bx, top, bw, bh, L[2])
                if math.random() < 0.3 then K.fill(bb, bx + bw / 2 - 3, top - 40, 6, 40, L[2]); if li == 3 then K.circle(bb, bx + bw / 2, top - 42, 5, K.C.red) end end
                if math.random() < 0.25 then K.poly(bb, { bx, top, bx + bw / 2, top - bw * 0.4, bx + bw, top }, L[2]) end
                -- windows
                local wc = mood == 4 and { K.C.pink, K.C.cyan, K.C.yellow } or { K.rgb(255, 220, 120), K.rgb(255, 240, 180), K.rgb(255, 200, 90) }
                local ww, wh = 8 + li * 2, 10 + li * 2
                for wy = top + 14, y + h - 20, wh + 10 do
                    for wx = bx + 10, bx + bw - ww - 8, ww + 8 do
                        if math.random() < L[3] * 0.6 then K.fill(bb, wx, wy, ww, wh, wc[math.random(#wc)]) end
                    end
                end
                bx = bx + bw + math.random(0, 12)
            end
        end
        K.seed()
    end
    G = K.game{ title = "City Skyline", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "New city", callback = function() seed = os.time() + math.random(1, 99999); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end },
          { text = "Mood…", callback = function() local o = {} for i, m in ipairs(MOODS) do o[i] = m[1] end K.choose("Mood", o, function(i) mood = i; st:saveSetting("mood", i); st:flush(); G.set(MOODS[i][1]); G.redraw(true) end) end } } } }
    G.set(MOODS[mood][1] .. " · every city is generated"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_skyline", is_doc_only = false }
