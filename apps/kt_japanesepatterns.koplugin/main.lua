-- Japanese Patterns: Traditional wagara patterns — seigaiha waves, asanoha hemp leaf, shippo circles, ichimatsu checks — in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.japanesepatterns = function(on_close)
    local K = require("ktkit")
    local st = K.settings("japanesepatterns")
    local s = st:readSetting("s") or { kind = 1, pal = 1, size = 90 }
    local KINDS = { "Seigaiha (waves)", "Shippo (seven treasures)", "Asanoha (hemp leaf)", "Ichimatsu (checks)", "Kikko (tortoiseshell)", "Uroko (scales)" }
    local PALS = { { "Indigo", K.C.navy, K.rgb(0xF4, 0xEE, 0xE0), K.C.blue }, { "Vermilion", K.rgb(0xC8, 0x32, 0x28), K.rgb(0xF8, 0xEC, 0xDC), K.C.orange }, { "Matcha", K.rgb(0x4A, 0x7A, 0x3A), K.rgb(0xEE, 0xF2, 0xDC), K.C.lime }, { "Sakura", K.rgb(0xD0, 0x60, 0x90), K.WHITE, K.C.lpink } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function clipLine(bb, x, y, w, h, x1, y1, x2, y2, t, c)
        if math.max(x1, x2) < x or math.min(x1, x2) > x + w or math.max(y1, y2) < y or math.min(y1, y2) > y + h then return end
        K.line(bb, K.clamp(x1, x, x + w), K.clamp(y1, y, y + h), K.clamp(x2, x, x + w), K.clamp(y2, y, y + h), t, c)
    end
    local function arc(bb, x, y, w, h, cx, cy, r, a0, a1, col, t)
        local n = math.max(8, math.floor(r / 4))
        local px, py
        for i = 0, n do
            local a = a0 + (a1 - a0) * i / n
            local qx, qy = cx + math.cos(a) * r, cy + math.sin(a) * r
            if px then clipLine(bb, x, y, w, h, px, py, qx, qy, t, col) end
            px, py = qx, qy
        end
    end
    local function paint(bb, x, y, w, h)
        local P = PALS[s.pal]
        local a = s.size
        K.fill(bb, x, y, w, h, P[3])
        if s.kind == 1 then
            for r = -1, math.ceil(h / (a / 4)) + 2 do
                for c = -1, math.ceil(w / a) + 1 do
                    local cx, cy = x + c * a + ((r % 2) * a / 2), y + r * a / 4
                    for k = 4, 1, -1 do
                        local rr = a / 2 * k / 4
                        if cy - rr >= y and cy <= y + h + a then
                            for py = math.max(cy - rr, y), math.min(cy, y + h - 1), 3 do
                                local dx = math.sqrt(math.max(0, rr * rr - (cy - py) ^ 2))
                                local x1, x2 = math.max(cx - dx, x), math.min(cx + dx, x + w)
                                if x2 > x1 then K.fill(bb, x1, py, x2 - x1, 3, k % 2 == 0 and P[2] or P[3]) end
                            end
                        end
                    end
                end
            end
        elseif s.kind == 2 then
            for r = 0, math.ceil(h / a) + 1 do for c = 0, math.ceil(w / a) + 1 do
                arc(bb, x, y, w, h, x + c * a, y + r * a, a / 2 * 1.414, 0, math.pi * 2, P[2], 4)
            end end
        elseif s.kind == 3 then
            local hh = a * 0.866
            for r = 0, math.ceil(h / hh) + 1 do for c = -1, math.ceil(w / a) + 1 do
                local cx, cy = x + c * a + (r % 2) * a / 2, y + r * hh
                for k = 0, 5 do
                    local ang = k * math.pi / 3
                    clipLine(bb, x, y, w, h, cx, cy, cx + math.cos(ang) * a, cy + math.sin(ang) * a, 3, P[2])
                    clipLine(bb, x, y, w, h, cx, cy, cx + math.cos(ang + math.pi / 6) * a * 0.577, cy + math.sin(ang + math.pi / 6) * a * 0.577, 2, P[4])
                end
            end end
        elseif s.kind == 4 then
            for r = 0, math.ceil(h / a) do for c = 0, math.ceil(w / a) do
                if (r + c) % 2 == 0 then K.fill(bb, x + c * a, y + r * a, math.min(a, x + w - (x + c * a)), math.min(a, y + h - (y + r * a)), P[2]) end
            end end
        elseif s.kind == 5 then
            local R = a / 2
            local hh = R * 1.732
            for r = -1, math.ceil(h / hh) + 1 do for c = -1, math.ceil(w / (R * 3)) + 1 do
                for half = 0, 1 do
                    local cx, cy = x + c * R * 3 + half * R * 1.5, y + r * hh + half * hh / 2
                    local pts = {}
                    for k = 0, 6 do local ang = k * math.pi / 3; pts[#pts + 1] = { cx + math.cos(ang) * R, cy + math.sin(ang) * R } end
                    for k = 1, 6 do clipLine(bb, x, y, w, h, pts[k][1], pts[k][2], pts[k + 1][1], pts[k + 1][2], 4, P[2]) end
                    for k = 1, 6 do clipLine(bb, x, y, w, h, cx + (pts[k][1] - cx) * 0.6, cy + (pts[k][2] - cy) * 0.6, cx + (pts[k + 1][1] - cx) * 0.6, cy + (pts[k + 1][2] - cy) * 0.6, 2, P[4]) end
                end
            end end
        else
            local hh = a * 0.6
            for r = 0, math.ceil(h / hh) do for c = -1, math.ceil(w / a) do
                local x0, y0 = x + c * a + ((r % 2) * a / 2), y + r * hh
                local pts = { math.max(x, math.min(x + w, x0)), math.min(y + h, y0 + hh), math.max(x, math.min(x + w, x0 + a / 2)), math.max(y, math.min(y + h, y0)), math.max(x, math.min(x + w, x0 + a)), math.min(y + h, y0 + hh) }
                if (r + c) % 2 == 0 then K.poly(bb, pts, P[2]) end
            end end
        end
    end
    G = K.game{ title = "Japanese Patterns", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Pattern…", callback = function() K.choose("Pattern", KINDS, function(i) s.kind = i; save(); G.set(KINDS[i]); G.redraw(true) end) end },
          { text = "Colours", callback = function() s.pal = s.pal % #PALS + 1; save(); G.set(PALS[s.pal][1]); G.redraw(true) end },
          { text = "Bigger", callback = function() s.size = math.min(220, s.size + 20); save(); G.redraw(true) end },
          { text = "Smaller", callback = function() s.size = math.max(40, s.size - 20); save(); G.redraw(true) end } } } }
    G.set(KINDS[s.kind]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_japanesepatterns", is_doc_only = false }
