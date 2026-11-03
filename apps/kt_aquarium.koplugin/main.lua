-- Aquarium: Build a colourful fish tank: tap to add fish, plants, shells and bubbles; it's saved
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.aquarium = function(on_close)
    local K = require("ktkit")
    local st = K.settings("aquarium")
    local items = st:readSetting("items") or {}
    local tool = 1
    local TOOLS = { "Fish", "Big fish", "Plant", "Coral", "Shell", "Bubbles", "Rock" }
    local G
    local function save() st:saveSetting("items", items); st:flush() end
    local function fish(bb, cx, cy, s, c, dir, c2)
        K.poly(bb, { cx - dir * s * 0.9, cy, cx - dir * s * 1.5, cy - s * 0.5, cx - dir * s * 1.5, cy + s * 0.5 }, c2)
        K.circle(bb, cx, cy, s, c)
        K.circle(bb, cx - dir * s * 0.3, cy, s * 0.6, c)
        K.circle(bb, cx + dir * s * 0.45, cy - s * 0.2, s * 0.18, K.WHITE); K.circle(bb, cx + dir * s * 0.5, cy - s * 0.2, s * 0.09, K.BLACK)
        K.fill(bb, cx - s * 0.1, cy - s * 0.95, s * 0.12, s * 1.9, c2)
    end
    local function paint(bb, x, y, w, h)
        for py = 0, h - 1, 8 do local t = py / h; K.fill(bb, x, y + py, w, 8, K.rgb(math.floor(120 - 90 * t), math.floor(210 - 110 * t), math.floor(240 - 90 * t))) end
        for k = 0, 4 do K.poly(bb, { x + w * (0.1 + k * 0.2), y, x + w * (0.16 + k * 0.2), y, x + w * (0.05 + k * 0.22), y + h * 0.8, x + w * (0.02 + k * 0.22), y + h * 0.8 }, K.rgb(150, 220, 245)) end
        K.fill(bb, x, y + h - 70, w, 70, K.rgb(230, 200, 140))
        for i = 0, w, 22 do K.circle(bb, x + i, y + h - 60 + (i * 37) % 30, 6, K.rgb(210, 175, 110)) end
        table.sort(items, function(a, b) local o = { Rock = 1, Plant = 2, Coral = 3, Shell = 4, Fish = 5, ["Big fish"] = 6, Bubbles = 7 } return (o[a.t] or 0) < (o[b.t] or 0) end)
        for _, it in ipairs(items) do
            local cx, cy = x + it.x, y + it.y
            local c, c2 = K.SEQ[it.c], K.SEQ[(it.c % #K.SEQ) + 1]
            if it.t == "Fish" then fish(bb, cx, cy, 24, c, it.d, c2)
            elseif it.t == "Big fish" then fish(bb, cx, cy, 48, c, it.d, c2)
            elseif it.t == "Plant" then
                local by = y + h - 50
                for k = -2, 2 do local px, py = cx + k * 10, by; for s = 1, 8 do local qx, qy = cx + k * 10 + math.sin(s * 0.8 + k) * 14, by - s * (by - cy) / 8; K.line(bb, px, py, qx, qy, 6, K.rgb(40, 140 + k * 15, 60)); px, py = qx, qy end end
            elseif it.t == "Coral" then
                local by = y + h - 50
                for k = -3, 3 do K.line(bb, cx, by, cx + k * 18, by - 60 - math.abs(k) * -8 - 40, 10, c); K.circle(bb, cx + k * 18, by - 100 + math.abs(k) * 8, 9, c) end
            elseif it.t == "Shell" then
                local by = y + h - 40
                K.poly(bb, { cx - 26, by, cx, by - 34, cx + 26, by }, K.rgb(250, 200, 190))
                for k = -2, 2 do K.line(bb, cx, by - 34, cx + k * 12, by, 2, K.rgb(200, 130, 120)) end
            elseif it.t == "Rock" then
                local by = y + h - 40
                K.circle(bb, cx, by, 50, K.rgb(120, 120, 130)); K.circle(bb, cx + 40, by + 10, 34, K.rgb(100, 100, 110))
            else
                for k = 0, 6 do K.circle(bb, cx + math.sin(k) * 10, cy - k * 30, 6 + k, K.WHITE, 2) end
            end
        end
        K.border(bb, x, y, w, h, 8, K.rgb(40, 40, 50))
    end
    local function tap(tx, ty)
        K.seed()
        items[#items + 1] = { t = TOOLS[tool], x = tx, y = math.min(ty, G.bh - 90), c = math.random(#K.SEQ), d = math.random() < 0.5 and -1 or 1 }
        while #items > 60 do table.remove(items, 1) end
        save(); G.redraw()
    end
    G = K.game{ title = "Aquarium", color = K.C.cyan, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Add: Fish", callback = function() tool = tool % #TOOLS + 1; K.setBtn(G.buttons[1][1], "Add: " .. TOOLS[tool]) end },
          { text = "Undo", callback = function() table.remove(items); save(); G.redraw() end },
          { text = "Empty tank", callback = function() K.confirm("Empty the aquarium?", function() items = {}; save(); G.redraw(true) end, "Empty") end } } } }
    G.set("Tap the water to add; the first button changes what you add"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_aquarium", is_doc_only = false }
