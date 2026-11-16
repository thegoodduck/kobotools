-- Gale: the bridge-building connection game (also known as Bridg-it). Link your dots across the board; every bridge blocks one of theirs.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gale = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    -- grid 0..2n: blue dots at (odd, even) link left-right; red dots at (even, odd) link top-bottom.
    -- link cells: 1..2n-1 with r+c even. Owned by blue: joins the two blue dots beside it; red: the two red dots.
    local function blueNbr(r, c) -- the two blue dots a link cell joins
        if r % 2 == 1 then return { r, c - 1 }, { r, c + 1 } end
        return { r - 1, c }, { r + 1, c }
    end
    local function redNbr(r, c)
        if r % 2 == 1 then return { r - 1, c }, { r + 1, c } end
        return { r, c - 1 }, { r, c + 1 }
    end
    local function moves(s)
        local out, M = {}, 2 * s.n
        for r = 1, M - 1 do for c = 1, M - 1 do if (r + c) % 2 == 0 and not s.l[r * 32 + c] then out[#out + 1] = { r, c } end end end
        return out
    end
    local function play(s, m)
        local l = D.copy1(s.l)
        l[m[1] * 32 + m[2]] = s.turn
        return { l = l, n = s.n, turn = 3 - s.turn, last = m }
    end
    -- 0-1 BFS: links still needed for player p to connect (0 = connected)
    local function cost(s, p)
        local M = 2 * s.n
        local nb = p == 1 and blueNbr or redNbr
        local dist, dq, h, t = {}, {}, 1000, 1000
        local function key(r, c) return r * 32 + c end
        -- adjacency from each dot: the four link cells around it
        for i = (p == 1 and 1 or 1), M - 1, 2 do
            local r, c = p == 1 and i or 0, p == 1 and 0 or i
            dist[key(r, c)] = 0; dq[t] = key(r, c); t = t + 1
        end
        while h < t do
            local k = dq[h]; h = h + 1
            local r, c = math.floor(k / 32), k % 32
            local d0 = dist[k]
            if (p == 1 and c == M) or (p == 2 and r == M) then return d0 end
            for _, dd in ipairs({ { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } }) do
                local lr, lc = r + dd[1], c + dd[2]
                if lr >= 1 and lr <= M - 1 and lc >= 1 and lc <= M - 1 then
                    local o = s.l[lr * 32 + lc]
                    if o ~= 3 - p then
                        local a, b = nb(lr, lc)
                        local other = (a[1] == r and a[2] == c) and b or a
                        local ok = other[1] >= 0 and other[1] <= M and other[2] >= 0 and other[2] <= M
                        if ok then
                            local w = o == p and 0 or 1
                            local ko = key(other[1], other[2])
                            if not dist[ko] or dist[ko] > d0 + w then
                                dist[ko] = d0 + w
                                if w == 0 then h = h - 1; dq[h] = ko else dq[t] = ko; t = t + 1 end
                            end
                        end
                    end
                end
            end
        end
        return 99
    end
    local function over(s)
        if cost(s, 1) == 0 then return 1 end
        if cost(s, 2) == 0 then return 2 end
    end
    local function eval(s) return (cost(s, 2) - cost(s, 1)) * 10 end
    local COL = { K.C.blue, K.C.red }
    local function geom(w, h, n)
        local M = 2 * n
        local cs = math.floor(math.min(w, h) / (M + 1))
        return cs, math.floor((w - cs * M) / 2), math.floor((h - cs * M) / 2)
    end
    D.run{
        app = "gale", title = "Gale", color = K.C.cyan, on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 3, 30 }, noise = 12,
        options = { { key = "n", label = "Board", choices = { "4 (quick)", "5 (classic)", "6", "7" }, values = { 4, 5, 6, 7 }, default = 2 } },
        rules = "Blue builds a chain of bridges from the LEFT edge to the RIGHT edge; Red from the TOP to the BOTTOM.\n\nOn your turn, connect two neighbouring dots of your colour with a bridge (tap between them). Bridges can't cross, so every bridge you build also blocks the bridge your opponent could have built in the same spot.\n\nThe first to connect their two sides wins. There are no draws.",
        new = function(opt) return { l = {}, n = opt.n, turn = 1 } end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("bridges needed: Blue %d · Red %d", cost(s, 1), cost(s, 2)) end,
        paint = function(bb, x, y, w, h, s, ui)
            local n = s.n
            local M = 2 * n
            local cs, ox, oy = geom(w, h, n)
            local function P(r, c) return x + ox + c * cs, y + oy + r * cs end
            K.fill(bb, x, y, w, h, K.WHITE)
            local ax, ay = P(0, 0)
            K.fill(bb, ax - cs * 0.5, ay, cs * 0.25, cs * M, K.C.lblue)
            K.fill(bb, ax + cs * M + cs * 0.25, ay, cs * 0.25, cs * M, K.C.lblue)
            K.fill(bb, ax, ay - cs * 0.5, cs * M, cs * 0.25, K.C.lred)
            K.fill(bb, ax, ay + cs * M + cs * 0.25, cs * M, cs * 0.25, K.C.lred)
            for r = 1, M - 1 do for c = 1, M - 1 do if (r + c) % 2 == 0 then
                local o = s.l[r * 32 + c]
                if o then
                    local a, b = (o == 1 and blueNbr or redNbr)(r, c)
                    local x0, y0 = P(a[1], a[2]) local x1, y1 = P(b[1], b[2])
                    K.line(bb, x0, y0, x1, y1, math.floor(cs * 0.28), COL[o])
                    if s.last and s.last[1] == r and s.last[2] == c then local cx, cy = P(r, c) K.circle(bb, cx, cy, cs * 0.12, K.C.yellow) end
                else
                    local cx, cy = P(r, c)
                    K.circle(bb, cx, cy, 3, K.LIGHT)
                end
            end end end
            for r = 0, M do for c = 0, M do
                local cx, cy = P(r, c)
                if r % 2 == 1 and c % 2 == 0 then K.rrect(bb, cx - cs * 0.3, cy - cs * 0.3, cs * 0.6, cs * 0.6, COL[1], math.floor(cs * 0.1))
                elseif r % 2 == 0 and c % 2 == 1 then K.rrect(bb, cx - cs * 0.3, cy - cs * 0.3, cs * 0.6, cs * 0.6, COL[2], math.floor(cs * 0.1)) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h, s.n)
            local best, bd = nil, (cs * 0.75) ^ 2
            for _, m in ipairs(moves(s)) do
                local d = (ox + m[2] * cs - tx) ^ 2 + (oy + m[1] * cs - ty) ^ 2
                if d < bd then bd, best = d, m end
            end
            return best
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gale", is_doc_only = false }
