-- Laundry Symbols: What do the care-label symbols mean? Drawn washing, drying, ironing, bleaching and dry-cleaning symbols
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.laundry = function(on_close)
    local K = require("ktkit")
    local SYM = {
        { "wash", 30, "Machine wash, cold (30 °C)" }, { "wash", 40, "Machine wash, warm (40 °C)" }, { "wash", 60, "Machine wash, hot (60 °C)" }, { "hand", nil, "Hand wash only" }, { "nowash", nil, "Do not wash" },
        { "bleach", nil, "Any bleach allowed" }, { "bleach2", nil, "Non-chlorine bleach only" }, { "nobleach", nil, "Do not bleach" },
        { "tumble", 1, "Tumble dry, low heat" }, { "tumble", 2, "Tumble dry, normal heat" }, { "notumble", nil, "Do not tumble dry" }, { "line", nil, "Line dry" }, { "flat", nil, "Dry flat" },
        { "iron", 1, "Iron, low heat (110 °C)" }, { "iron", 2, "Iron, medium heat (150 °C)" }, { "iron", 3, "Iron, high heat (200 °C)" }, { "noiron", nil, "Do not iron" },
        { "dry", nil, "Dry-clean" }, { "nodry", nil, "Do not dry-clean" },
    }
    local sel = 1
    local G
    local function draw(bb, cx, cy, s, sym, col)
        local k, v = sym[1], sym[2]
        local function X() K.line(bb, cx - s * 0.5, cy - s * 0.5, cx + s * 0.5, cy + s * 0.5, 6, K.C.red); K.line(bb, cx - s * 0.5, cy + s * 0.5, cx + s * 0.5, cy - s * 0.5, 6, K.C.red) end
        if k == "wash" or k == "hand" or k == "nowash" then
            K.line(bb, cx - s * 0.45, cy - s * 0.2, cx - s * 0.35, cy + s * 0.3, 5, col); K.line(bb, cx - s * 0.35, cy + s * 0.3, cx + s * 0.35, cy + s * 0.3, 5, col); K.line(bb, cx + s * 0.35, cy + s * 0.3, cx + s * 0.45, cy - s * 0.2, 5, col)
            for i = 0, 8 do local t = i / 8; K.circle(bb, cx - s * 0.42 + t * s * 0.84, cy - s * 0.12 + math.sin(t * 6.28 * 2) * s * 0.04, 3, col) end
            if v then K.drawText(bb, tostring(v), math.floor(s * 0.28), cx - s / 2, cy - s * 0.08, s, s * 0.35, col, true) end
            if k == "hand" then K.circle(bb, cx, cy - s * 0.32, s * 0.12, col) end
            if k == "nowash" then X() end
        elseif k:find("bleach") then
            K.line(bb, cx, cy - s * 0.4, cx - s * 0.45, cy + s * 0.35, 5, col); K.line(bb, cx - s * 0.45, cy + s * 0.35, cx + s * 0.45, cy + s * 0.35, 5, col); K.line(bb, cx + s * 0.45, cy + s * 0.35, cx, cy - s * 0.4, 5, col)
            if k == "bleach2" then K.line(bb, cx - s * 0.12, cy + s * 0.25, cx + s * 0.05, cy - s * 0.15, 4, col); K.line(bb, cx + s * 0.02, cy + s * 0.25, cx + s * 0.19, cy - s * 0.15, 4, col) end
            if k == "nobleach" then X() end
        elseif k == "tumble" or k == "notumble" or k == "line" or k == "flat" then
            K.border(bb, cx - s * 0.4, cy - s * 0.4, s * 0.8, s * 0.8, 5, col)
            if k == "tumble" or k == "notumble" then K.ring(bb, cx, cy, s * 0.3, col, 5); if v then for d = 1, v do K.circle(bb, cx + (d - (v + 1) / 2) * s * 0.15, cy, 5, col) end end end
            if k == "line" then K.line(bb, cx - s * 0.3, cy - s * 0.3, cx, cy - s * 0.1, 4, col); K.line(bb, cx, cy - s * 0.1, cx + s * 0.3, cy - s * 0.3, 4, col) end
            if k == "flat" then K.fill(bb, cx - s * 0.25, cy - 2, s * 0.5, 5, col) end
            if k == "notumble" then X() end
        elseif k == "iron" or k == "noiron" then
            K.poly(bb, { cx - s * 0.45, cy + s * 0.25, cx + s * 0.4, cy + s * 0.25, cx + s * 0.4, cy - s * 0.1, cx - s * 0.1, cy - s * 0.1 }, col)
            K.line(bb, cx + s * 0.1, cy - s * 0.1, cx + s * 0.15, cy - s * 0.3, 5, col); K.line(bb, cx + s * 0.15, cy - s * 0.3, cx + s * 0.4, cy - s * 0.3, 5, col)
            if v then for d = 1, v do K.circle(bb, cx + (d - (v + 1) / 2) * s * 0.15, cy + s * 0.08, 5, K.WHITE) end end
            if k == "noiron" then X() end
        else
            K.ring(bb, cx, cy, s * 0.38, col, 5)
            if k == "nodry" then X() end
        end
    end
    local function paint(bb, x, y, w, h)
        local cols = 5
        local cw = math.floor((w - 20) / cols)
        for i, sym in ipairs(SYM) do
            local cx, cy = x + 10 + ((i - 1) % cols + 0.5) * cw, y + 20 + (math.floor((i - 1) / cols) + 0.5) * cw * 0.9
            if i == sel then K.rrect(bb, cx - cw / 2 + 6, cy - cw * 0.45 + 4, cw - 12, cw * 0.9 - 8, K.C.lyellow, 14) end
            draw(bb, cx, cy, cw * 0.6, sym, K.C.navy)
        end
        local ty = y + 20 + math.ceil(#SYM / cols) * cw * 0.9 + 20
        K.drawText(bb, SYM[sel][3], 34, x, ty, w, 50, K.BLACK, true)
    end
    local function tap(tx, ty)
        local cols = 5
        local cw = math.floor((G.bw - 20) / cols)
        local c, r = math.floor((tx - 10) / cw), math.floor((ty - 20) / (cw * 0.9))
        local i = r * cols + c + 1
        if c >= 0 and c < cols and SYM[i] then sel = i; G.redraw() end
    end
    G = K.game{ title = "Laundry Symbols", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀", callback = function() sel = (sel - 2) % #SYM + 1; G.redraw() end }, { text = "▶", callback = function() sel = sel % #SYM + 1; G.redraw() end } } } }
    G.set("Tap a symbol: tub = wash, triangle = bleach, square = dry, iron, circle = dry-clean"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_laundry", is_doc_only = false }
