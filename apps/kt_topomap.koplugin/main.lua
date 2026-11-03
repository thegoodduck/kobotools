-- Topo Maps: Invent islands and mountain ranges: generated terrain with colour elevation bands and contour lines
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.topomap = function(on_close)
    local K = require("ktkit")
    local st = K.settings("topomap")
    local seed = os.time()
    local mode = st:readSetting("mode", 1)
    local MODES = { "Island", "Mountains", "Archipelago", "Valley" }
    local G
    local function hash(ix, iy, s) local n = math.sin(ix * 127.1 + iy * 311.7 + s * 74.7) * 43758.5453; return n - math.floor(n) end
    local function noise(px, py, s)
        local ix, iy = math.floor(px), math.floor(py)
        local fx, fy = px - ix, py - iy
        local ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        local a, b, c, d = hash(ix, iy, s), hash(ix + 1, iy, s), hash(ix, iy + 1, s), hash(ix + 1, iy + 1, s)
        return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy
    end
    local function height(u, v)
        local s = seed % 997
        local n = noise(u * 3, v * 3, s) * 0.5 + noise(u * 6, v * 6, s + 1) * 0.25 + noise(u * 12, v * 12, s + 2) * 0.125 + noise(u * 24, v * 24, s + 3) * 0.0625
        local du, dv = u - 0.5, v - 0.5
        if mode == 1 then return n - (du * du + dv * dv) * 2.2 + 0.15
        elseif mode == 2 then return n * 1.2 - 0.1
        elseif mode == 3 then return n - 0.38 + noise(u * 2, v * 2, s + 7) * 0.3
        else return n + math.abs(du) * 0.9 - 0.3 end
    end
    local BANDS = { { -9, 20, 70, 150 }, { 0.0, 40, 110, 190 }, { 0.08, 230, 220, 160 }, { 0.12, 120, 180, 90 }, { 0.25, 80, 150, 70 }, { 0.38, 170, 160, 90 }, { 0.5, 150, 110, 70 }, { 0.62, 210, 210, 210 }, { 0.72, 255, 255, 255 } }
    local function band(hgt) local k = 1 for i, b in ipairs(BANDS) do if hgt >= b[1] then k = i end end return k end
    local function paint(bb, x, y, w, h)
        local B = 5
        local cache = {}
        local prev = {}
        for py = 0, h - 1, B do
            local row = {}
            for px = 0, w - 1, B do
                local hgt = height(px / w, py / h)
                local k = band(hgt)
                row[px] = k
                local c = cache[k]
                if not c then local b = BANDS[k]; c = K.rgb(b[2], b[3], b[4]); cache[k] = c end
                local edge = (row[px - B] and row[px - B] ~= k) or (prev[px] and prev[px] ~= k)
                K.fill(bb, x + px, y + py, B, B, edge and (k <= 2 and K.rgb(20, 50, 110) or K.rgb(90, 70, 50)) or c)
            end
            prev = row
        end
        K.border(bb, x, y, w, h, 4, K.DARK)
        -- compass
        K.poly(bb, { x + w - 70, y + 30, x + w - 84, y + 80, x + w - 56, y + 80 }, K.C.red)
        K.drawText(bb, "N", 24, x + w - 90, y + 80, 40, 30, K.BLACK, true)
    end
    G = K.game{ title = "Topo Maps", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "New land", callback = function() seed = os.time() + math.random(1, 99999); G.redraw(true) end },
          { text = "Terrain…", callback = function() K.choose("Terrain", MODES, function(i) mode = i; st:saveSetting("mode", i); st:flush(); G.set(MODES[i]); G.redraw(true) end) end } } } }
    G.set(MODES[mode] .. " · contour lines at each elevation band"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_topomap", is_doc_only = false }
