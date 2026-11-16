-- Game of Y: connect all three sides of a triangle. Simple rules, no draws, and a computer that plays by simulating thousands of games.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gamey = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local geomCache = {}
    local function geo(n)
        if geomCache[n] then return geomCache[n] end
        local cells, id, nbr = {}, {}, {}
        for r = 1, n do for c = 1, r do cells[#cells + 1] = { r, c }; id[r * 32 + c] = #cells end end
        for i, rc in ipairs(cells) do
            local r, c = rc[1], rc[2]
            nbr[i] = {}
            for _, d in ipairs({ { 0, -1 }, { 0, 1 }, { -1, -1 }, { -1, 0 }, { 1, 0 }, { 1, 1 } }) do
                local j = id[(r + d[1]) * 32 + c + d[2]]
                if j then nbr[i][#nbr[i] + 1] = j end
            end
        end
        local side = {}
        for i, rc in ipairs(cells) do side[i] = (rc[2] == 1 and 1 or 0) + (rc[2] == rc[1] and 2 or 0) + (rc[1] == n and 4 or 0) end
        geomCache[n] = { cells = cells, id = id, nbr = nbr, side = side, N = #cells }
        return geomCache[n]
    end
    local function groupSides(G, b, start, p)
        local seen, st, mask = { [start] = true }, { start }, 0
        while #st > 0 do
            local i = table.remove(st)
            mask = bit.bor(mask, G.side[i])
            for _, j in ipairs(G.nbr[i]) do if b[j] == p and not seen[j] then seen[j] = true; st[#st + 1] = j end end
        end
        return mask
    end
    local function moves(s)
        local out = {}
        for i = 1, geo(s.n).N do if not s.b[i] then out[#out + 1] = { i } end end
        return out
    end
    local function play(s, m)
        local b = D.copy1(s.b)
        b[m[1]] = s.turn
        return { b = b, n = s.n, turn = 3 - s.turn, last = m[1] }
    end
    local function over(s)
        if not s.last then return end
        local p = s.b[s.last]
        if groupSides(geo(s.n), s.b, s.last, p) == 7 then return p end
    end
    -- random fill: the full board always has exactly one winner
    local function rollout(s)
        local G = geo(s.n)
        local b, empt = {}, {}
        for i = 1, G.N do b[i] = s.b[i]; if not b[i] then empt[#empt + 1] = i end end
        for i = #empt, 2, -1 do local j = math.random(i); empt[i], empt[j] = empt[j], empt[i] end
        local p = s.turn
        for _, i in ipairs(empt) do b[i] = p; p = 3 - p end
        local seen = {}
        for i = 1, G.N do
            if b[i] == 1 and not seen[i] and bit.band(G.side[i], 1) ~= 0 then
                local st, mask = { i }, 0
                seen[i] = true
                while #st > 0 do
                    local k = table.remove(st)
                    mask = bit.bor(mask, G.side[k])
                    for _, j in ipairs(G.nbr[k]) do if b[j] == 1 and not seen[j] then seen[j] = true; st[#st + 1] = j end end
                end
                if mask == 7 then return 1 end
            end
        end
        return 2
    end
    local COL = { K.C.blue, K.C.red }
    local function layout(w, h, n)
        local d = math.min(w / (n + 0.4), h / ((n - 1) * 0.87 + 1.4))
        local top = (h - (n - 1) * 0.87 * d) / 2
        return function(r, c) return w / 2 + (c - (r + 1) / 2) * d, top + (r - 1) * d * 0.87 end, d
    end
    D.run{
        app = "gamey", title = "Game of Y", color = K.C.lime, on_close = on_close,
        names = { "Blue", "Red" }, ai = "mcts", rollout = rollout, ai_time = { 0.3, 1.5, 4 }, easy_iters = 200,
        options = { { key = "n", label = "Board", choices = { "7 (quick)", "9", "11", "13" }, values = { 7, 9, 11, 13 }, default = 2 } },
        rules = "Build one connected group of your stones that touches ALL THREE sides of the triangle. Corner points count for both of their sides.\n\nTake turns placing one stone on any empty point; stones never move. Neighbours are the up-to-six points around a point.\n\nThere are no draws: when the board is full, exactly one player has a Y. Tip: the centre is strong, and a group touching two sides threatens to reach the third from many places.\n\nTap an empty point to play.",
        new = function(opt) return { b = {}, n = opt.n, turn = 1 } end,
        moves = moves, play = play, over = over,
        paint = function(bb, x, y, w, h, s, ui)
            local G = geo(s.n)
            local P, d = layout(w, h, s.n)
            K.fill(bb, x, y, w, h, K.WHITE)
            local ax, ay = P(1, 1)
            local bx, by = P(s.n, 1)
            local cx, cy = P(s.n, s.n)
            local m = d * 0.7
            K.line(bb, x + ax, y + ay - m, x + bx - m * 0.87, y + by + m * 0.5, 8, K.C.green)
            K.line(bb, x + ax, y + ay - m, x + cx + m * 0.87, y + cy + m * 0.5, 8, K.C.orange)
            K.line(bb, x + bx - m * 0.87, y + by + m * 0.5, x + cx + m * 0.87, y + cy + m * 0.5, 8, K.C.purple)
            for i, rc in ipairs(G.cells) do
                local px, py = P(rc[1], rc[2])
                for _, j in ipairs(G.nbr[i]) do
                    if j > i then local qx, qy = P(G.cells[j][1], G.cells[j][2]) K.line(bb, x + px, y + py, x + qx, y + qy, 2, K.LIGHT) end
                end
            end
            for i, rc in ipairs(G.cells) do
                local px, py = P(rc[1], rc[2])
                local p = s.b[i]
                if p then D.stone(K, bb, x + px, y + py, d * 0.42, COL[p]) else K.circle(bb, x + px, y + py, d * 0.18, K.C.lyellow); K.circle(bb, x + px, y + py, d * 0.18, K.GRAY, 2) end
                if s.last == i then K.circle(bb, x + px, y + py, d * 0.13, K.WHITE) end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local G = geo(s.n)
            local P, d = layout(w, h, s.n)
            local best, bd = nil, (d * 0.55) ^ 2
            for i, rc in ipairs(G.cells) do
                if not s.b[i] then
                    local px, py = P(rc[1], rc[2])
                    local dd = (px - tx) ^ 2 + (py - ty) ^ 2
                    if dd < bd then bd, best = dd, i end
                end
            end
            if best then return { best } end
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gamey", is_doc_only = false }
