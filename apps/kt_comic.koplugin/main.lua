-- Comic Strip: Make a three-panel comic: pick scenes, characters and type speech bubbles
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.comic = function(on_close)
    local K = require("ktkit")
    local st = K.settings("comic")
    local panels = st:readSetting("panels") or { { bg = 1, ch = 1, ch2 = 2, text = "Hello!" }, { bg = 2, ch = 1, ch2 = 2, text = "Nice day for reading." }, { bg = 3, ch = 1, ch2 = 0, text = "The end." } }
    local BGS = { { "Sky", K.C.sky }, { "Sunset", K.C.lorange }, { "Night", K.C.navy }, { "Forest", K.C.lgreen }, { "Sea", K.C.lteal }, { "Room", K.C.lbrown } }
    local CHARS = { "☺", "☻", "♞", "☃", "✈", "☘", "★", "♥" }
    local sel = 1
    local G
    local function save() st:saveSetting("panels", panels); st:flush() end
    local function paint(bb, x, y, w, h)
        local ph = math.floor(h / 3)
        for i, p in ipairs(panels) do
            local py = y + (i - 1) * ph
            local bgc = BGS[p.bg][2]
            K.fill(bb, x + 6, py + 6, w - 12, ph - 12, bgc)
            if p.bg == 3 then for k = 1, 12 do K.circle(bb, x + (k * 89) % (w - 20) + 10, py + 20 + (k * 37) % (ph / 2), 3, K.WHITE) end end
            if p.bg == 4 then for k = 0, 5 do K.poly(bb, { x + 60 + k * 170, py + ph - 12, x + 120 + k * 170, py + ph * 0.45, x + 180 + k * 170, py + ph - 12 }, K.C.green) end end
            K.fill(bb, x + 6, py + ph - 60, w - 12, 48, p.bg == 5 and K.C.blue or K.C.lbrown)
            K.drawText(bb, CHARS[p.ch] or "", math.floor(ph * 0.4), x + 30, py + ph * 0.38, 220, ph * 0.5, K.BLACK)
            if (p.ch2 or 0) > 0 then K.drawText(bb, CHARS[p.ch2], math.floor(ph * 0.4), x + w - 250, py + ph * 0.38, 220, ph * 0.5, K.C.red) end
            if p.text and p.text ~= "" then
                local bw2 = math.min(w - 280, K.textWidth(p.text, 30) + 50)
                K.rbox(bb, x + 200, py + 30, bw2, 90, K.WHITE, K.BLACK, 3, 40)
                K.poly(bb, { x + 220, py + 112, x + 250, py + 112, x + 170, py + 160 }, K.BLACK)
                K.drawWrapped(bb, p.text, 30, x + 225, py + 52, bw2 - 50, K.BLACK)
            end
            K.border(bb, x + 6, py + 6, w - 12, ph - 12, sel == i and 8 or 5, sel == i and K.C.orange or K.BLACK)
        end
    end
    local function tap(_, ty) sel = math.min(3, math.floor(ty / (G.bh / 3)) + 1); G.set("Panel " .. sel .. " selected"); G.redraw() end
    G = K.game{ title = "Comic Strip", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Scene", callback = function() local p = panels[sel]; p.bg = p.bg % #BGS + 1; save(); G.redraw() end },
          { text = "Hero", callback = function() local p = panels[sel]; p.ch = p.ch % #CHARS + 1; save(); G.redraw() end },
          { text = "Friend", callback = function() local p = panels[sel]; p.ch2 = ((p.ch2 or 0) + 1) % (#CHARS + 1); save(); G.redraw() end },
          { text = "Speech…", callback = function() local p = panels[sel]; K.input("Speech bubble (panel " .. sel .. ")", "", function(t) p.text = t; save(); G.redraw() end, p.text or "") end } } } }
    G.set("Tap a panel, then change its scene, characters and speech"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_comic", is_doc_only = false }
