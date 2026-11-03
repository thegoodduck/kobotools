-- Face Maker: Build cartoon faces: pick face shape, eyes, mouth, hair, glasses and colours, or randomise
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.facemaker = function(on_close)
    local K = require("ktkit")
    local st = K.settings("facemaker")
    local f = st:readSetting("f") or { skin = 2, hair = 1, hairc = 1, eyes = 1, eyec = 1, mouth = 1, glasses = 1, brows = 1, cheeks = true, bg = 1 }
    local SKIN = { { 255, 224, 196 }, { 240, 196, 150 }, { 210, 160, 110 }, { 160, 110, 70 }, { 110, 70, 45 }, { 150, 220, 150 } }
    local HAIRC = { { 40, 30, 20 }, { 120, 70, 30 }, { 230, 190, 90 }, { 200, 60, 30 }, { 160, 160, 170 }, { 60, 90, 220 }, { 220, 60, 150 } }
    local EYEC = { { 70, 50, 30 }, { 40, 110, 200 }, { 50, 150, 70 }, { 20, 20, 20 } }
    local BG = { K.C.lblue, K.C.lyellow, K.C.lpink, K.C.lgreen, K.C.lpurple }
    local PARTS = { { "hair", 6, "Hair style" }, { "eyes", 5, "Eyes" }, { "mouth", 6, "Mouth" }, { "glasses", 4, "Glasses" }, { "brows", 3, "Eyebrows" } }
    local G
    local function rgb(t) return K.rgb(t[1], t[2], t[3]) end
    local function save() st:saveSetting("f", f); st:flush() end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, BG[f.bg])
        local cx, cy = x + w / 2, y + h * 0.45
        local R = math.min(w, h) * 0.3
        local skin, hc = rgb(SKIN[f.skin]), rgb(HAIRC[f.hairc])
        -- back hair
        if f.hair == 2 or f.hair == 5 then K.rrect(bb, cx - R * 1.15, cy - R * 1.1, R * 2.3, R * (f.hair == 5 and 2.6 or 1.9), hc, R) end
        K.fill(bb, cx - R * 0.3, cy + R * 0.8, R * 0.6, R * 0.6, skin)
        K.rrect(bb, cx - R * 1.6, cy + R * 1.3, R * 3.2, math.min(R * 1.2, y + h - (cy + R * 1.3)), K.SEQ[(f.bg * 3) % #K.SEQ + 1], math.floor(R * 0.3))
        K.circle(bb, cx, cy, R, skin)
        K.circle(bb, cx - R, cy + R * 0.05, R * 0.18, skin); K.circle(bb, cx + R, cy + R * 0.05, R * 0.18, skin)
        -- front hair
        if f.hair == 1 then K.poly(bb, { cx - R, cy - R * 0.2, cx - R * 0.8, cy - R * 0.9, cx, cy - R * 1.15, cx + R * 0.8, cy - R * 0.9, cx + R, cy - R * 0.2, cx + R * 0.5, cy - R * 0.55, cx - R * 0.3, cy - R * 0.5 }, hc)
        elseif f.hair == 2 or f.hair == 5 then K.poly(bb, { cx - R, cy - R * 0.1, cx - R * 0.7, cy - R * 0.95, cx + R * 0.7, cy - R * 0.95, cx + R, cy - R * 0.1, cx + R * 0.2, cy - R * 0.6 }, hc)
        elseif f.hair == 3 then for k = -4, 4 do K.circle(bb, cx + k * R * 0.22, cy - R * 0.85 + math.abs(k) * R * 0.05, R * 0.24, hc) end
        elseif f.hair == 4 then K.rrect(bb, cx - R * 0.25, cy - R * 1.45, R * 0.5, R * 0.75, hc, R * 0.2) end
        -- eyes
        local ey = cy - R * 0.1
        for _, s in ipairs({ -1, 1 }) do
            local ex = cx + s * R * 0.38
            if f.eyes == 1 then K.circle(bb, ex, ey, R * 0.16, K.WHITE); K.circle(bb, ex, ey, R * 0.09, rgb(EYEC[f.eyec])); K.circle(bb, ex + R * 0.03, ey - R * 0.03, R * 0.03, K.WHITE)
            elseif f.eyes == 2 then K.circle(bb, ex, ey, R * 0.07, K.BLACK)
            elseif f.eyes == 3 then K.line(bb, ex - R * 0.12, ey + R * 0.03, ex, ey - R * 0.06, 5, K.BLACK); K.line(bb, ex, ey - R * 0.06, ex + R * 0.12, ey + R * 0.03, 5, K.BLACK)
            elseif f.eyes == 4 then K.circle(bb, ex, ey, R * 0.2, K.WHITE); K.circle(bb, ex, ey + R * 0.04, R * 0.13, rgb(EYEC[f.eyec])); K.circle(bb, ex - R * 0.04, ey, R * 0.05, K.WHITE)
            else K.line(bb, ex - R * 0.12, ey, ex + R * 0.12, ey, 6, K.BLACK) end
            if f.brows == 1 then K.line(bb, ex - R * 0.14, ey - R * 0.26, ex + R * 0.14, ey - R * 0.3, 6, hc)
            elseif f.brows == 2 then K.line(bb, ex - s * R * 0.14, ey - R * 0.36, ex + s * R * 0.14, ey - R * 0.24, 6, hc) end
        end
        if f.cheeks then K.circle(bb, cx - R * 0.55, cy + R * 0.25, R * 0.12, K.rgb(250, 150, 150)); K.circle(bb, cx + R * 0.55, cy + R * 0.25, R * 0.12, K.rgb(250, 150, 150)) end
        K.line(bb, cx, cy, cx - R * 0.06, cy + R * 0.2, 4, K.rgb(150, 100, 80)); K.line(bb, cx - R * 0.06, cy + R * 0.2, cx + R * 0.04, cy + R * 0.22, 4, K.rgb(150, 100, 80))
        local my = cy + R * 0.45
        if f.mouth == 1 then for k = -5, 5 do local t = k / 5; K.circle(bb, cx + t * R * 0.35, my + (1 - t * t) * R * 0.12, 4, K.rgb(150, 40, 50)) end
        elseif f.mouth == 2 then K.poly(bb, { cx - R * 0.35, my, cx + R * 0.35, my, cx + R * 0.2, my + R * 0.22, cx - R * 0.2, my + R * 0.22 }, K.rgb(150, 40, 50)); K.fill(bb, cx - R * 0.28, my, R * 0.56, R * 0.06, K.WHITE)
        elseif f.mouth == 3 then K.circle(bb, cx, my + R * 0.06, R * 0.1, K.rgb(150, 40, 50))
        elseif f.mouth == 4 then K.line(bb, cx - R * 0.25, my + R * 0.08, cx + R * 0.25, my + R * 0.08, 6, K.rgb(150, 40, 50))
        elseif f.mouth == 5 then for k = -5, 5 do local t = k / 5; K.circle(bb, cx + t * R * 0.3, my + R * 0.15 - (1 - t * t) * R * 0.1, 4, K.rgb(150, 40, 50)) end
        else K.poly(bb, { cx - R * 0.3, my, cx + R * 0.3, my, cx, my + R * 0.18 }, K.rgb(150, 40, 50)); K.circle(bb, cx + R * 0.12, my + R * 0.14, R * 0.07, K.rgb(240, 110, 130)) end
        if f.glasses == 2 then for _, s in ipairs({ -1, 1 }) do K.circle(bb, cx + s * R * 0.38, ey, R * 0.24, K.DARK, 6) end K.line(bb, cx - R * 0.14, ey, cx + R * 0.14, ey, 6, K.DARK)
        elseif f.glasses == 3 then for _, s in ipairs({ -1, 1 }) do K.rrect(bb, cx + s * R * 0.38 - R * 0.24, ey - R * 0.14, R * 0.48, R * 0.28, K.rgb(20, 20, 30), 10) end K.line(bb, cx - R * 0.14, ey, cx + R * 0.14, ey, 6, K.DARK)
        elseif f.glasses == 4 then for _, s in ipairs({ -1, 1 }) do K.border(bb, cx + s * R * 0.38 - R * 0.24, ey - R * 0.17, R * 0.48, R * 0.34, 6, K.C.red, 8) end K.line(bb, cx - R * 0.14, ey, cx + R * 0.14, ey, 6, K.C.red) end
    end
    local function cycle(k, n) f[k] = f[k] % n + 1; save(); G.redraw() end
    G = K.game{ title = "Face Maker", color = K.C.pink, paint = paint, on_close = on_close, rows = {
        { { text = "Hair", callback = function() cycle("hair", 6) end }, { text = "Hair colour", callback = function() cycle("hairc", #HAIRC) end }, { text = "Skin", callback = function() cycle("skin", #SKIN) end }, { text = "Eyes", callback = function() cycle("eyes", 5) end } },
        { { text = "Eye colour", callback = function() cycle("eyec", #EYEC) end }, { text = "Mouth", callback = function() cycle("mouth", 6) end }, { text = "Glasses", callback = function() cycle("glasses", 4) end }, { text = "Random", callback = function() K.seed(); f = { skin = math.random(#SKIN), hair = math.random(6), hairc = math.random(#HAIRC), eyes = math.random(5), eyec = math.random(#EYEC), mouth = math.random(6), glasses = math.random(4), brows = math.random(3), cheeks = math.random() < 0.5, bg = math.random(#BG) }; save(); G.redraw(true) end } } } }
    G.set("Tap the buttons to change each feature"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_facemaker", is_doc_only = false }
