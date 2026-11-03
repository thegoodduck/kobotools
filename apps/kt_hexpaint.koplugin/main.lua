-- Hex Painter: Paint a honeycomb of hexagons: pick colours, flood-fill, random patterns; saved automatically
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hexpaint = function(on_close)
    local K = require("ktkit")
    local st = K.settings("hexpaint")
    local COLS = { K.WHITE, K.BLACK, K.C.red, K.C.orange, K.C.yellow, K.C.lime, K.C.green, K.C.teal, K.C.cyan, K.C.blue, K.C.navy, K.C.purple, K.C.pink, K.C.brown }
    local PALH = 100
    local R = 46
    local grid = st:readSetting("grid") or {}
    local sel, fillMode = 3, false
    local centres
    local G
    local function layout(w, h)
        centres = {}
        local dx, dy = math.sqrt(3) * R, 1.5 * R
        local rows = math.floor((h - PALH - R) / dy)
        local cols = math.floor((w - dx / 2) / dx)
        local ox = (w - (cols * dx + dx / 2)) / 2 + dx / 2
        for r = 0, rows - 1 do for c = 0, cols - 1 do
            centres[#centres + 1] = { ox + c * dx + (r % 2) * dx / 2, R + r * dy, r, c }
        end end
    end
    local function hex(bb, cx, cy, rr, col)
        local pts = {}
        for k = 0, 5 do local a = math.rad(60 * k - 30); pts[#pts + 1] = cx + rr * math.cos(a); pts[#pts + 1] = cy + rr * math.sin(a) end
        K.poly(bb, pts, col)
    end
    local function save() st:saveSetting("grid", grid); st:flush() end
    local function paint(bb, x, y, w, h)
        if not centres then layout(w, h) end
        K.fill(bb, x, y, w, h, K.LIGHT)
        for i, c in ipairs(centres) do
            hex(bb, x + c[1], y + c[2], R, K.GRAY)
            hex(bb, x + c[1], y + c[2], R - 3, COLS[grid[i] or 1])
        end
        local n = #COLS
        local sw = (w - 20) / n
        for i = 1, n do
            local sx = x + 10 + (i - 1) * sw
            K.rrect(bb, sx + 4, y + h - PALH + 12, sw - 8, PALH - 24, COLS[i], 10)
            K.border(bb, sx + 4, y + h - PALH + 12, sw - 8, PALH - 24, i == sel and 6 or 2, i == sel and K.C.red or K.GRAY, 10)
        end
    end
    local function nearest(tx, ty)
        local best, bd = nil, R * R
        for i, c in ipairs(centres) do local d = (c[1] - tx) ^ 2 + (c[2] - ty) ^ 2; if d < bd then bd, best = d, i end end
        return best
    end
    local function neighbours(i)
        local c = centres[i]
        local out = {}
        for j, o in ipairs(centres) do if j ~= i and (o[1] - c[1]) ^ 2 + (o[2] - c[2]) ^ 2 < (2.1 * R) ^ 2 then out[#out + 1] = j end end
        return out
    end
    local function tap(tx, ty)
        if ty > G.bh - PALH then
            local i = math.floor((tx - 10) / ((G.bw - 20) / #COLS)) + 1
            if i >= 1 and i <= #COLS then sel = i; G.redraw() end
            return
        end
        local i = nearest(tx, ty)
        if not i then return end
        if fillMode then
            local from = grid[i] or 1
            if from ~= sel then
                local stack = { i }
                while #stack > 0 do
                    local k = table.remove(stack)
                    if (grid[k] or 1) == from then grid[k] = sel; for _, nb in ipairs(neighbours(k)) do if (grid[nb] or 1) == from then stack[#stack + 1] = nb end end end
                end
            end
        else grid[i] = sel end
        save(); G.redraw()
    end
    G = K.game{ title = "Hex Painter", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Mode: paint", callback = function() fillMode = not fillMode; K.setBtn(G.buttons[1][1], fillMode and "Mode: fill" or "Mode: paint"); G.set(fillMode and "Fill mode: tap floods a same-coloured area" or "Paint mode: tap colours one hexagon") end },
          { text = "Random", callback = function() K.seed(); for i = 1, #centres do grid[i] = math.random(3, #COLS) end save(); G.redraw(true) end },
          { text = "Rings", callback = function()
              local mid = centres[math.floor(#centres / 2)]
              for i, c in ipairs(centres) do grid[i] = 3 + math.floor(math.sqrt((c[1] - mid[1]) ^ 2 + (c[2] - mid[2]) ^ 2) / (1.6 * R)) % (#COLS - 2) end
              save(); G.redraw(true) end },
          { text = "Clear", callback = function() K.confirm("Clear the honeycomb?", function() grid = {}; save(); G.redraw(true) end, "Clear") end } } } }
    G.set("Pick a colour below, then tap hexagons"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hexpaint", is_doc_only = false }
