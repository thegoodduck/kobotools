-- Paint by Numbers: Colour generated pictures by number: sunsets, mountains, flowers. More cells every level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.paintbynum = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("paintbynum")
    local level = st:readSetting("level", 1)
    local SCENES = {
        { "Sunset", { { 70, 30, 110 }, { 230, 90, 140 }, { 245, 150, 40 }, { 250, 220, 60 }, { 30, 90, 170 }, { 15, 40, 90 } }, function(u, v)
            if (u - 0.62) ^ 2 + ((v - 0.45) * 1.1) ^ 2 < 0.018 then return 4 end
            if v > 0.75 then return 6 end
            if v > 0.52 then return 5 end
            if v < 0.17 then return 1 end
            if v < 0.33 then return 2 end
            return 3 end },
        { "Mountains", { { 140, 200, 245 }, { 250, 220, 60 }, { 110, 110, 130 }, { 250, 250, 250 }, { 40, 150, 60 }, { 40, 110, 190 } }, function(u, v)
            if (u - 0.2) ^ 2 + (v - 0.15) ^ 2 < 0.008 then return 2 end
            local ridge = 0.5 - 0.28 * math.max(0, 1 - math.abs(u - 0.55) * 3) - 0.14 * math.max(0, 1 - math.abs(u - 0.15) * 4)
            if v > 0.82 and u > 0.45 then return 6 end
            if v > 0.68 then return 5 end
            if v > ridge then return v < ridge + 0.07 and 4 or 3 end
            return 1 end },
        { "Flower", { { 200, 235, 250 }, { 230, 40, 90 }, { 250, 200, 30 }, { 50, 150, 50 }, { 120, 80, 40 }, { 250, 140, 170 } }, function(u, v)
            local cx, cy = 0.5, 0.38
            local dx, dy = u - cx, v - cy
            local r = math.sqrt(dx * dx + dy * dy)
            local a = math.atan2(dy, dx)
            if r < 0.08 then return 3 end
            if r < 0.22 + 0.06 * math.cos(a * 6) then return r < 0.15 and 6 or 2 end
            if math.abs(u - 0.5) < 0.025 and v > cy then return 4 end
            if v > 0.85 then return 5 end
            if v > 0.62 and math.abs((u - 0.5) + (v - 0.7) * 0.8) < 0.06 then return 4 end
            return 1 end },
        { "Rainbow", { { 230, 30, 30 }, { 245, 140, 20 }, { 245, 220, 30 }, { 40, 170, 60 }, { 40, 90, 210 }, { 150, 220, 250 }, { 60, 140, 60 } }, function(u, v)
            if v > 0.8 then return 7 end
            local r = math.sqrt((u - 0.5) ^ 2 + (v - 0.85) ^ 2)
            if r > 0.62 or r < 0.3 then return 6 end
            return math.min(5, math.floor((0.62 - r) / 0.064) + 1) end },
        { "Sailboat", { { 160, 210, 250 }, { 250, 250, 250 }, { 220, 40, 40 }, { 120, 70, 30 }, { 30, 100, 190 }, { 15, 50, 120 }, { 250, 210, 60 } }, function(u, v)
            if (u - 0.85) ^ 2 + (v - 0.12) ^ 2 < 0.005 then return 7 end
            if v > 0.62 + 0.02 * math.sin(u * 20) then return v > 0.8 and 6 or 5 end
            if v > 0.52 and v < 0.62 and u > 0.25 and u < 0.75 and (u - 0.25) > (v - 0.52) * 0.8 and (0.75 - u) > (v - 0.52) * 0.8 then return 4 end
            if u > 0.5 and u < 0.52 and v > 0.15 then return 4 end
            if u < 0.5 and v > 0.18 and v < 0.5 and (0.5 - u) < (v - 0.18) * 0.9 then return 2 end
            if u > 0.52 and v > 0.22 and v < 0.5 and (u - 0.52) < (v - 0.22) * 0.7 then return 3 end
            return 1 end },
    }
    local scene, seeds, cellCol, filled, V, sel, G, won
    local PALH = 120
    local function setup()
        scene = SCENES[math.random(#SCENES)]
        local n = math.min(170, 30 + level * 10)
        local w, h = G.bw, G.bh - PALH
        local ny = math.floor(math.sqrt(n * h / w) + 0.5)
        local nx = math.max(2, math.floor(n / ny + 0.5))
        seeds, cellCol, filled = {}, {}, {}
        for j = 0, ny - 1 do for i = 0, nx - 1 do
            local sx = (i + 0.15 + math.random() * 0.7) * w / nx
            local sy = (j + 0.15 + math.random() * 0.7) * h / ny
            seeds[#seeds + 1] = { sx, sy }
            cellCol[#seeds] = scene[3](sx / w, sy / h)
        end end
        V = nil; sel = 1; won = false
    end
    local function build(w, h)
        local B = 4
        local cols, rows = math.ceil(w / B), math.ceil(h / B)
        local lab = {}
        for j = 0, rows - 1 do
            local py = j * B + B / 2
            local r = {}
            for i = 0, cols - 1 do
                local px = i * B + B / 2
                local best, bd = 1, 1e18
                for k = 1, #seeds do local s = seeds[k]; local dx, dy = s[1] - px, s[2] - py; local d = dx * dx + dy * dy; if d < bd then bd, best = d, k end end
                r[i] = best
            end
            lab[j] = r
        end
        V = { lab = lab, cols = cols, rows = rows, B = B }
    end
    local function rgbOf(i) local c = scene[2][i]; return K.rgb(c[1], c[2], c[3]) end
    local function left() local n = 0 for k = 1, #seeds do if filled[k] ~= cellCol[k] then n = n + 1 end end return n end
    local function status() G.set(won and ("Level " .. level .. " · " .. scene[1] .. " finished! ★ New ▶") or ("Level " .. level .. " · " .. scene[1] .. " · " .. left() .. " cells to colour")) end
    local function paint(bb, x, y, w, h)
        local ph = h - PALH
        if not V then build(w, ph) end
        local cache = {}
        for j = 0, V.rows - 1 do
            local r = V.lab[j]
            local i = 0
            while i < V.cols do
                local k = r[i]
                local i2 = i
                while i2 + 1 < V.cols and r[i2 + 1] == k do i2 = i2 + 1 end
                local f = filled[k]
                local c = f and (cache[f] or rgbOf(f)) or K.WHITE
                if f then cache[f] = c end
                K.fill(bb, x + i * V.B, y + j * V.B, math.min(w - i * V.B, (i2 - i + 1) * V.B), math.min(V.B, ph - j * V.B), c)
                i = i2 + 1
            end
        end
        if not won then
            for j = 0, V.rows - 1 do
                local r, r2 = V.lab[j], V.lab[j + 1]
                for i = 0, V.cols - 1 do
                    local k = r[i]
                    if (i + 1 < V.cols and r[i + 1] ~= k) or (r2 and r2[i] ~= k) then K.fill(bb, x + i * V.B, y + j * V.B, 2, 2, K.GRAY) end
                end
            end
            for k, s in ipairs(seeds) do
                if filled[k] ~= cellCol[k] then
                    K.drawText(bb, cellCol[k], 32, x + s[1] - 24, y + s[2] - 20, 48, 40, filled[k] and K.C.red or (cellCol[k] == sel and K.C.blue or K.DARK), cellCol[k] == sel)
                end
            end
        end
        K.border(bb, x, y, w, ph, 3, K.BLACK)
        -- palette strip
        local n = #scene[2]
        local sw = math.floor((w - 20) / n)
        for i = 1, n do
            local sx = x + 10 + (i - 1) * sw
            K.rrect(bb, sx + 6, y + ph + 14, sw - 12, PALH - 24, rgbOf(i), 14)
            if i == sel then K.border(bb, sx + 2, y + ph + 10, sw - 4, PALH - 16, 6, K.BLACK, 16) end
            local c = scene[2][i]
            local lum = 0.3 * c[1] + 0.59 * c[2] + 0.11 * c[3]
            K.drawText(bb, i, 40, sx, y + ph + 14, sw, PALH - 24, lum > 140 and K.BLACK or K.WHITE, true)
        end
    end
    local function tap(tx, ty)
        local ph = G.bh - PALH
        if ty > ph then
            local n = #scene[2]
            local i = math.floor((tx - 10) / math.floor((G.bw - 20) / n)) + 1
            if i >= 1 and i <= n then sel = i; G.redraw() end
            return
        end
        if won or not V then return end
        local i, j = math.floor(tx / V.B), math.floor(ty / V.B)
        local k = V.lab[j] and V.lab[j][i]
        if not k then return end
        filled[k] = sel
        if left() == 0 then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    G = K.game{ title = "Paint by Numbers", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New ▶", callback = function() if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Hint", callback = function() for k = 1, #seeds do if filled[k] ~= cellCol[k] then sel = cellCol[k]; break end end status(); G.redraw() end },
          { text = "Fill colour", callback = function() for k = 1, #seeds do if cellCol[k] == sel then filled[k] = sel end end if left() == 0 then won = true end status(); G.redraw(true) end },
          { text = "Help", callback = function() K.viewer("Paint by Numbers", "Pick a colour from the strip at the bottom, then tap every cell with that number. Numbers for the selected colour are shown in blue; wrong colours show their number in red.\n\nFinish the picture to level up: each level adds more, smaller cells.\n\nHint selects a colour that still has cells left; Fill colour paints all cells of the selected colour at once.") end } } } }
    setup(); status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_paintbynum", is_doc_only = false }
