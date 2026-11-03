-- Maze Art: Generated mazes painted in rainbow colours by distance from the centre; print-like and hypnotic
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mazeart = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("mazeart")
    local cs = st:readSetting("cell", 28)
    local pal = st:readSetting("pal", 1)
    local PALS = { "Rainbow", "Fire", "Ocean", "Mono + path" }
    local R, C, dist, walls, maxd, path
    local G
    local function hue(t)
        if pal == 1 then
            local h = t * 5
            local i = math.floor(h) % 6; local f = h - math.floor(h)
            local q, p = math.floor(255 * (1 - f)), math.floor(255 * f)
            local rgb = ({ { 255, p, 0 }, { q, 255, 0 }, { 0, 255, p }, { 0, q, 255 }, { p, 0, 255 }, { 255, 0, q } })[i + 1]
            return K.rgb(math.floor(rgb[1] * 0.85), math.floor(rgb[2] * 0.85), math.floor(rgb[3] * 0.85))
        elseif pal == 2 then return K.rgb(255, math.floor(230 * (1 - t)), math.floor(60 * (1 - t)))
        elseif pal == 3 then return K.rgb(math.floor(20 + 60 * t), math.floor(200 - 120 * t), math.floor(240 - 80 * t))
        else return K.WHITE end
    end
    local function gen(w, h)
        C, R = math.floor(w / cs), math.floor(h / cs)
        walls = {}
        for r = 1, R do walls[r] = {} for c = 1, C do walls[r][c] = { true, true } end end -- right, bottom
        local seen = {}
        for r = 1, R do seen[r] = {} end
        local stack = { { math.random(R), math.random(C) } }
        seen[stack[1][1]][stack[1][2]] = true
        while #stack > 0 do
            local t = stack[#stack]
            local r, c = t[1], t[2]
            local opts = {}
            if r > 1 and not seen[r - 1][c] then opts[#opts + 1] = { r - 1, c } end
            if r < R and not seen[r + 1][c] then opts[#opts + 1] = { r + 1, c } end
            if c > 1 and not seen[r][c - 1] then opts[#opts + 1] = { r, c - 1 } end
            if c < C and not seen[r][c + 1] then opts[#opts + 1] = { r, c + 1 } end
            if #opts == 0 then table.remove(stack) else
                local n = opts[math.random(#opts)]
                if n[1] == r then walls[r][math.min(c, n[2])][1] = false else walls[math.min(r, n[1])][c][2] = false end
                seen[n[1]][n[2]] = true
                stack[#stack + 1] = n
            end
        end
        -- BFS distance from the centre
        dist = {}
        for r = 1, R do dist[r] = {} end
        local sr, sc = math.ceil(R / 2), math.ceil(C / 2)
        dist[sr][sc] = 0
        local q, qi = { { sr, sc } }, 1
        maxd = 0
        local prev = {}
        while qi <= #q do
            local r, c = q[qi][1], q[qi][2]; qi = qi + 1
            local d = dist[r][c]
            if d > maxd then maxd = d end
            local nb = {}
            if c < C and not walls[r][c][1] then nb[#nb + 1] = { r, c + 1 } end
            if c > 1 and not walls[r][c - 1][1] then nb[#nb + 1] = { r, c - 1 } end
            if r < R and not walls[r][c][2] then nb[#nb + 1] = { r + 1, c } end
            if r > 1 and not walls[r - 1][c][2] then nb[#nb + 1] = { r - 1, c } end
            for _, n in ipairs(nb) do if not dist[n[1]][n[2]] then dist[n[1]][n[2]] = d + 1; prev[n[1] * 1000 + n[2]] = { r, c }; q[#q + 1] = n end end
        end
        -- path from a corner to the centre
        path = {}
        local p = { 1, 1 }
        while p do path[p[1] * 1000 + p[2]] = true; p = prev[p[1] * 1000 + p[2]] end
    end
    local function paint(bb, x, y, w, h)
        if not walls then gen(w, h) end
        local ox, oy = x + math.floor((w - C * cs) / 2), y + math.floor((h - R * cs) / 2)
        K.fill(bb, x, y, w, h, K.rgb(0x18, 0x18, 0x20))
        for r = 1, R do for c = 1, C do
            local col = hue(dist[r][c] / math.max(1, maxd))
            if pal == 4 and path[r * 1000 + c] then col = K.C.red end
            K.fill(bb, ox + (c - 1) * cs, oy + (r - 1) * cs, cs, cs, col)
        end end
        local wc = pal == 4 and K.BLACK or K.rgb(0x18, 0x18, 0x20)
        local t = math.max(2, math.floor(cs / 6))
        for r = 1, R do for c = 1, C do
            local px, py = ox + (c - 1) * cs, oy + (r - 1) * cs
            if walls[r][c][1] then K.fill(bb, px + cs - t / 2, py - t / 2, t, cs + t, wc) end
            if walls[r][c][2] then K.fill(bb, px - t / 2, py + cs - t / 2, cs + t, t, wc) end
        end end
        K.border(bb, ox - t, oy - t, C * cs + 2 * t, R * cs + 2 * t, t, wc)
    end
    G = K.game{ title = "Maze Art", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "New", callback = function() walls = nil; G.redraw(true) end },
          { text = "Finer", callback = function() cs = math.max(12, cs - 6); st:saveSetting("cell", cs); st:flush(); walls = nil; G.redraw(true) end },
          { text = "Bolder", callback = function() cs = math.min(80, cs + 8); st:saveSetting("cell", cs); st:flush(); walls = nil; G.redraw(true) end },
          { text = "Colours…", callback = function() K.choose("Colours", PALS, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.set(PALS[i]); G.redraw(true) end) end } } } }
    G.set("Colour shows how far each square is from the centre"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mazeart", is_doc_only = false }
