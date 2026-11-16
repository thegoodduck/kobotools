-- Sim: six dots, fifteen lines. Take turns colouring lines; the first to complete a triangle in their own colour loses.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sim = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local E, IDX = {}, {}
    for a = 1, 6 do for b = a + 1, 6 do E[#E + 1] = { a, b }; IDX[a * 8 + b] = #E end end
    local function e(a, b) if a > b then a, b = b, a end return IDX[a * 8 + b] end
    local TRI = {}
    for a = 1, 6 do for b = a + 1, 6 do for c = b + 1, 6 do TRI[#TRI + 1] = { e(a, b), e(b, c), e(a, c) } end end end
    local TRIOF = {}
    for i = 1, 15 do TRIOF[i] = {} end
    for _, t in ipairs(TRI) do for _, x in ipairs(t) do table.insert(TRIOF[x], t) end end
    local function moves(s)
        local out = {}
        for i = 1, 15 do if not s.e[i] then out[#out + 1] = { i } end end
        return out
    end
    local function play(s, m)
        local n = D.copy1(s.e)
        n[m[1]] = s.turn
        return { e = n, turn = 3 - s.turn, last = m[1] }
    end
    local function loseTri(s)
        if not s.last then return end
        local p = s.e[s.last]
        for _, t in ipairs(TRIOF[s.last]) do if s.e[t[1]] == p and s.e[t[2]] == p and s.e[t[3]] == p then return t end end
    end
    local function over(s)
        if loseTri(s) then return 3 - s.e[s.last] end
    end
    local function safe(s, p)
        local n = 0
        for i = 1, 15 do if not s.e[i] then
            local ok = true
            for _, t in ipairs(TRIOF[i]) do
                local c = 0
                for _, x in ipairs(t) do if x ~= i and s.e[x] == p then c = c + 1 end end
                if c == 2 then ok = false break end
            end
            if ok then n = n + 1 end
        end end
        return n
    end
    local function eval(s) return safe(s, 1) - safe(s, 2) end
    local function pts(x, y, w, h)
        local r = math.min(w, h) * 0.4
        local cx, cy = x + w / 2, y + h / 2
        local P = {}
        for i = 1, 6 do local a = (i - 1) / 6 * 2 * math.pi - math.pi / 2 P[i] = { cx + r * math.cos(a), cy + r * math.sin(a) } end
        return P, r
    end
    local COL = { K.C.blue, K.C.red }
    D.run{
        app = "sim", title = "Sim", color = K.C.indigo or K.C.navy, on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.2, 1.2, 3 }, ai_depth = { 1, 4, 30 }, noise = 2,
        order = function(s, m)
            local sc = 0
            for _, t in ipairs(TRIOF[m[1]]) do for _, x in ipairs(t) do if x ~= m[1] and s.e[x] == s.turn then sc = sc - 1 end end end
            return sc
        end,
        rules = "Six dots, fifteen possible lines between them. Take turns colouring one uncoloured line in your colour.\n\nThe first player to complete a TRIANGLE of three lines in their own colour (with corners on any three dots) LOSES. Triangles with mixed colours don't count.\n\nA draw is impossible: by the time all 15 lines are coloured somebody must have a triangle. The second player can always win with perfect play — good luck going first!\n\nTap a grey line to colour it. A dashed outline shows lines that would complete a triangle for you.",
        new = function() return { e = {}, turn = 1 } end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("%d lines left · safe for you: %d", 15 - (function() local n = 0 for i = 1, 15 do if s.e[i] then n = n + 1 end end return n end)(), safe(s, s.turn)) end,
        paint = function(bb, x, y, w, h, s, ui)
            local P, R = pts(x, y, w, h)
            K.fill(bb, x, y, w, h, K.WHITE)
            local bad = loseTri(s)
            local badset = {}
            for _, i in ipairs(bad or {}) do badset[i] = true end
            for i, ed in ipairs(E) do
                local a, b = P[ed[1]], P[ed[2]]
                local c = s.e[i]
                if c then
                    K.line(bb, a[1], a[2], b[1], b[2], badset[i] and 16 or 10, badset[i] and K.C.orange or COL[c])
                    if badset[i] then K.line(bb, a[1], a[2], b[1], b[2], 6, COL[c]) end
                else
                    -- would this line complete a triangle for the player to move?
                    local deadly = false
                    for _, t in ipairs(TRIOF[i]) do
                        local n = 0
                        for _, x2 in ipairs(t) do if x2 ~= i and s.e[x2] == s.turn then n = n + 1 end end
                        if n == 2 then deadly = true end
                    end
                    for k = 0, 19, 2 do
                        local f0, f1 = k / 20, (k + 1) / 20
                        K.line(bb, a[1] + (b[1] - a[1]) * f0, a[2] + (b[2] - a[2]) * f0, a[1] + (b[1] - a[1]) * f1, a[2] + (b[2] - a[2]) * f1, deadly and 3 or 4, deadly and K.LIGHT or K.GRAY)
                    end
                end
            end
            if s.last then
                local ed = E[s.last]
                local a, b = P[ed[1]], P[ed[2]]
                K.circle(bb, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, 12, K.C.yellow)
            end
            for i = 1, 6 do D.stone(K, bb, P[i][1], P[i][2], R * 0.07, K.DARK) end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local P, R = pts(0, 0, w, h)
            local best, bd = nil, (R * 0.12) ^ 2
            for i, ed in ipairs(E) do if not s.e[i] then
                local a, b = P[ed[1]], P[ed[2]]
                local vx, vy = b[1] - a[1], b[2] - a[2]
                local t = ((tx - a[1]) * vx + (ty - a[2]) * vy) / (vx * vx + vy * vy)
                if t > 0.08 and t < 0.92 then
                    local px, py = a[1] + vx * t, a[2] + vy * t
                    local d = (px - tx) ^ 2 + (py - ty) ^ 2
                    if d < bd then bd, best = d, i end
                end
            end end
            if best then return { best } end
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sim", is_doc_only = false }
