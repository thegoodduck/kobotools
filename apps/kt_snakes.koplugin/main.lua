-- Snakes & Ladders: Classic colour board for 2–4 players or computers
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.snakes = function(on_close)
    local K = require("ktkit")
    K.seed()
    local SN = { [16] = 6, [47] = 26, [49] = 11, [56] = 53, [62] = 19, [64] = 60, [87] = 24, [93] = 73, [95] = 75, [98] = 78 }
    local LD = { [1] = 38, [4] = 14, [9] = 31, [21] = 42, [28] = 84, [36] = 44, [51] = 67, [71] = 91, [80] = 100 }
    local players, pos, cur, last, G
    local cols = { K.C.red, K.C.blue, K.C.green, K.C.yellow }
    local names = { "Red", "Blue", "Green", "Yellow" }
    local function setup(n, cpu)
        players, pos, cur, last = {}, {}, 1, nil
        for i = 1, n do players[i] = { cpu = i > 1 and cpu }; pos[i] = 0 end
    end
    local function cellXY(n, gr)
        local r = math.floor((n - 1) / 10)
        local c = (n - 1) % 10
        if r % 2 == 1 then c = 9 - c end
        local x, y = gr.xy(10 - r, c + 1)
        return x, y
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, 10, 10)
        for n = 1, 100 do
            local cx, cy = cellXY(n, gr)
            K.box(bb, x + cx, y + cy, gr.cell, gr.cell, K.LSEQ[(n % 9) + 1], K.GRAY, 1)
            K.drawTextL(bb, tostring(n), 22, x + cx + 5, y + cy + 3, K.DARK)
        end
        local function mid(n) local cx, cy = cellXY(n, gr) return x + cx + gr.cell / 2, y + cy + gr.cell / 2 end
        -- ladders: two rails with rungs
        local cs = gr.cell
        for a, b in pairs(LD) do
            local x1, y1 = mid(a); local x2, y2 = mid(b)
            local dx, dy = x2 - x1, y2 - y1
            local len = math.sqrt(dx * dx + dy * dy)
            local nx, ny = -dy / len * cs * 0.16, dx / len * cs * 0.16
            local n = math.max(2, math.floor(len / (cs * 0.36)))
            for k = 1, n - 1 do
                local t = k / n
                K.line(bb, x1 + dx * t - nx, y1 + dy * t - ny, x1 + dx * t + nx, y1 + dy * t + ny, 5, K.C.brown)
            end
            for sgn = -1, 1, 2 do
                K.line(bb, x1 + sgn * nx, y1 + sgn * ny, x2 + sgn * nx, y2 + sgn * ny, 9, K.BLACK)
                K.line(bb, x1 + sgn * nx, y1 + sgn * ny, x2 + sgn * nx, y2 + sgn * ny, 5, K.C.brown)
            end
        end
        -- snakes: a tapered sine-wave body (outlined, banded), head with eyes at the top square
        local SCOL = { K.C.green, K.C.purple, K.C.orange, K.C.teal, K.C.pink }
        local keys = {}
        for a in pairs(SN) do keys[#keys + 1] = a end
        table.sort(keys)
        for si, a in ipairs(keys) do
            local x1, y1 = mid(a); local x2, y2 = mid(SN[a])
            local dx, dy = x2 - x1, y2 - y1
            local len = math.max(1, math.sqrt(dx * dx + dy * dy))
            local ux, uy = dx / len, dy / len
            local amp = cs * 0.28
            local waves = math.max(1, math.floor(len / (cs * 1.5) + 0.5))
            local col = SCOL[(si - 1) % #SCOL + 1]
            local steps = math.floor(len / 3)
            local function at(t)
                local o = amp * math.sin(t * waves * 2 * math.pi) * math.sqrt(math.sin(math.pi * t))
                return x1 + dx * t - uy * o, y1 + dy * t + ux * o, cs * (0.15 - 0.10 * t) + 3
            end
            for pass = 1, 2 do
                for k = 0, steps do
                    local px, py, r = at(k / steps)
                    if pass == 1 then K.circle(bb, px, py, r + 3, K.BLACK)
                    else K.circle(bb, px, py, r, ((k * len / steps) % (cs * 0.42) < cs * 0.09) and K.C.yellow or col) end
                end
            end
            -- head: a bit wider than the neck, two eyes facing up the body, forked tongue
            local hr = math.floor(cs * 0.2)
            K.disc(bb, x1, y1, hr + 3, col, K.BLACK, 3)
            local ex, ey = -uy * hr * 0.45, ux * hr * 0.45
            for sgn = -1, 1, 2 do
                local cx, cy = x1 + sgn * ex - ux * hr * 0.15, y1 + sgn * ey - uy * hr * 0.15
                K.circle(bb, cx, cy, math.max(4, hr * 0.32), K.WHITE)
                K.circle(bb, cx - ux * 2, cy - uy * 2, math.max(2, hr * 0.15), K.BLACK)
            end
            local tx, ty = x1 - ux * (hr + 14), y1 - uy * (hr + 14)
            K.line(bb, x1 - ux * hr, y1 - uy * hr, tx, ty, 3, K.C.red)
            K.line(bb, tx, ty, tx - ux * 6 - uy * 6, ty - uy * 6 + ux * 6, 3, K.C.red)
            K.line(bb, tx, ty, tx - ux * 6 + uy * 6, ty - uy * 6 - ux * 6, 3, K.C.red)
        end
        for i = 1, #players do
            if pos[i] > 0 then
                local cx, cy = mid(pos[i])
                local ox = ({ -1, 1, -1, 1 })[i] * gr.cell / 5
                local oy = ({ -1, -1, 1, 1 })[i] * gr.cell / 5
                K.disc(bb, cx + ox, cy + oy, math.floor(gr.cell / 5), cols[i], K.BLACK, 3)
            end
        end
    end
    local function status()
        local s = {}
        for i = 1, #players do s[#s + 1] = names[i] .. " " .. pos[i] end
        G.set((last or "") .. "   " .. table.concat(s, "  ") .. "   ▶ " .. names[cur])
    end
    local roll
    roll = function()
        if pos[cur] >= 100 then return end
        local d = math.random(6)
        local p = pos[cur] + d
        local note = names[cur] .. " rolls " .. d
        if p > 100 then p = pos[cur]; note = note .. " (needs exact)" end
        if LD[p] then note = note .. " ↑ladder"; p = LD[p] elseif SN[p] then note = note .. " ↓snake"; p = SN[p] end
        pos[cur] = p
        last = note
        if p == 100 then
            status(); G.redraw(true)
            K.info(names[cur] .. " wins!")
            return
        end
        if d ~= 6 then cur = cur % #players + 1 end
        status(); G.redraw()
        if players[cur].cpu then require("ui/uimanager"):scheduleIn(1.5, roll) end
    end
    setup(2, true)
    G = K.game{ title = "Snakes & Ladders", color = K.C.green, square = true, paint = paint, on_close = on_close, rows = {
        { { text = "Roll", bg = K.C.lyellow, callback = function() if not players[cur].cpu then roll() end end },
          { text = "New game", callback = function()
            K.choose("Players", { "You vs 1 computer", "You vs 3 computers", "2 players", "3 players", "4 players" }, function(i)
                local n = ({ 2, 4, 2, 3, 4 })[i]
                setup(n, i <= 2); last = "New game"; status(); G.redraw(true)
            end) end } } } }
    last = "Six = roll again"
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_snakes", is_doc_only = false }
