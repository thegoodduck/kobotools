-- Flag Maker: Design your own flag: stripes, crosses, cantons and emblems; tap a part to recolour it
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.flagmaker = function(on_close)
    local K = require("ktkit")
    local st = K.settings("flagmaker")
    local COLS = { K.C.red, K.WHITE, K.C.blue, K.C.yellow, K.C.green, K.BLACK, K.C.orange, K.C.navy, K.C.lblue, K.C.purple, K.C.teal, K.C.brown }
    local LAYOUTS = { "Three horizontal stripes", "Three vertical stripes", "Nordic cross", "Saltire (X)", "Canton", "Diagonal split", "Two horizontal", "Centre band", "Chevron" }
    local EMBLEMS = { "None", "Star", "Circle", "Sun", "Crescent", "Three stars" }
    local f = st:readSetting("f") or { layout = 1, c = { 1, 2, 3 }, emblem = 1, ec = 4 }
    local G
    local function save() st:saveSetting("f", f); st:flush() end
    local function region(u, v)
        local L = f.layout
        if L == 1 then return v < 1 / 3 and 1 or (v < 2 / 3 and 2 or 3)
        elseif L == 2 then return u < 1 / 3 and 1 or (u < 2 / 3 and 2 or 3)
        elseif L == 3 then if math.abs(v - 0.5) < 0.1 or math.abs(u - 0.38) < 0.07 then return 2 end return 1
        elseif L == 4 then if math.abs(u - v) < 0.09 or math.abs(u - (1 - v)) < 0.09 then return 2 end return 1
        elseif L == 5 then if u < 0.42 and v < 0.5 then return 2 end return v * 6 % 2 < 1 and 1 or 3
        elseif L == 6 then return v < 1 - u and 1 or 2
        elseif L == 7 then return v < 0.5 and 1 or 2
        elseif L == 8 then return math.abs(v - 0.5) < 0.18 and 2 or 1
        else if u < 0.45 * (1 - math.abs(v - 0.5) * 2) then return 3 end return v < 0.5 and 1 or 2 end
    end
    local function emblemAt(bb, cx, cy, s, col)
        local E = f.emblem
        local function star(x0, y0, r)
            local p = {}
            for k = 0, 9 do local a = -math.pi / 2 + k * math.pi / 5; local rr = k % 2 == 0 and r or r * 0.4; p[#p + 1] = x0 + rr * math.cos(a); p[#p + 1] = y0 + rr * math.sin(a) end
            K.poly(bb, p, col)
        end
        if E == 2 then star(cx, cy, s)
        elseif E == 3 then K.circle(bb, cx, cy, s * 0.8, col)
        elseif E == 4 then K.circle(bb, cx, cy, s * 0.5, col); for k = 0, 11 do local a = k * math.pi / 6; K.line(bb, cx + math.cos(a) * s * 0.6, cy + math.sin(a) * s * 0.6, cx + math.cos(a) * s * 0.95, cy + math.sin(a) * s * 0.95, 6, col) end
        elseif E == 5 then K.circle(bb, cx, cy, s * 0.75, col); K.circle(bb, cx + s * 0.25, cy - s * 0.1, s * 0.62, COLS[f.c[region(0.5, 0.5)]]); star(cx + s * 0.55, cy, s * 0.25)
        elseif E == 6 then for k = -1, 1 do star(cx + k * s * 0.9, cy, s * 0.4) end end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xDD, 0xE4, 0xEC))
        local fw = w - 80
        local fh = math.floor(fw * 2 / 3)
        local fx, fy = x + 40, y + math.floor((h - fh) / 2) - 40
        local B = 4
        for py = 0, fh - 1, B do
            local px, start = 0, 0
            local cur = region(0, (py + 2) / fh)
            while px < fw do
                px = px + B
                local r = px < fw and region((px + 2) / fw, (py + 2) / fh)
                if px >= fw or r ~= cur then K.fill(bb, fx + start, fy + py, math.min(px, fw) - start, math.min(B, fh - py), COLS[f.c[cur]]); start = px; cur = r end
            end
        end
        local ex, ey = fx + fw / 2, fy + fh / 2
        if f.layout == 5 then ex, ey = fx + fw * 0.21, fy + fh * 0.25 elseif f.layout == 9 then ex, ey = fx + fw * 0.15, fy + fh / 2 elseif f.layout == 3 then ex, ey = fx + fw * 0.19, fy + fh * 0.22 end
        if f.emblem > 1 then emblemAt(bb, ex, ey, fh * (f.layout == 5 and 0.16 or 0.2), COLS[f.ec]) end
        K.border(bb, fx, fy, fw, fh, 2, K.DARK)
        K.fill(bb, fx - 14, fy - 10, 8, fh + 200, K.rgb(0x80, 0x70, 0x60))
        K.drawText(bb, LAYOUTS[f.layout] .. " · " .. EMBLEMS[f.emblem], 26, x, fy + fh + 30, w, 36, K.DARK, true)
        K.drawText(bb, "Tap a part of the flag to change its colour; tap the emblem to recolour it", 22, x, fy + fh + 70, w, 30, K.GRAY)
    end
    local function tap(tx, ty)
        local fw = G.bw - 80
        local fh = math.floor(fw * 2 / 3)
        local fx, fy = 40, math.floor((G.bh - fh) / 2) - 40
        if tx < fx or tx > fx + fw or ty < fy or ty > fy + fh then return end
        local ex, ey = fx + fw / 2, fy + fh / 2
        if f.layout == 5 then ex, ey = fx + fw * 0.21, fy + fh * 0.25 elseif f.layout == 9 then ex, ey = fx + fw * 0.15, fy + fh / 2 elseif f.layout == 3 then ex, ey = fx + fw * 0.19, fy + fh * 0.22 end
        if f.emblem > 1 and (tx - ex) ^ 2 + (ty - ey) ^ 2 < (fh * 0.2) ^ 2 then f.ec = f.ec % #COLS + 1
        else local r = region((tx - fx) / fw, (ty - fy) / fh); f.c[r] = f.c[r] % #COLS + 1 end
        save(); G.redraw()
    end
    G = K.game{ title = "Flag Maker", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Layout ▶", callback = function() f.layout = f.layout % #LAYOUTS + 1; save(); G.redraw(true) end },
          { text = "Emblem ▶", callback = function() f.emblem = f.emblem % #EMBLEMS + 1; save(); G.redraw() end },
          { text = "Random", callback = function() K.seed(); f.layout = math.random(#LAYOUTS); f.emblem = math.random(#EMBLEMS); local a, b, c = math.random(#COLS), math.random(#COLS), math.random(#COLS); while b == a do b = math.random(#COLS) end while c == b do c = math.random(#COLS) end f.c = { a, b, c }; f.ec = math.random(#COLS); save(); G.redraw(true) end } } } }
    G.set("Design a flag"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_flagmaker", is_doc_only = false }
