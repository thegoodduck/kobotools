-- Sim: six dots, fifteen lines. Colour lines in turn; whoever first makes a triangle of their own colour loses
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local E, TRI = {}, {}
    for a = 1, 6 do for b = a + 1, 6 do E[#E + 1] = { a, b } end end
    local idx = {}
    for i, e in ipairs(E) do idx[e[1] * 8 + e[2]] = i; idx[e[2] * 8 + e[1]] = i end
    for a = 1, 6 do for b = a + 1, 6 do for c = b + 1, 6 do TRI[#TRI + 1] = { idx[a * 8 + b], idx[b * 8 + c], idx[a * 8 + c] } end end end
    -- the triangles through each edge
    local through = {}
    for i = 1, #E do through[i] = {} end
    for _, t in ipairs(TRI) do for _, e in ipairs(t) do table.insert(through[e], t) end end
    local function makesTri(c, i, p)
        for _, t in ipairs(through[i]) do
            local n = 0
            for _, e in ipairs(t) do if e == i or c[e] == p then n = n + 1 end end
            if n == 3 then return t end
        end
    end
    local function moves(s)
        local out = {}
        for i = 1, #E do if s.c[i] == 0 then out[#out + 1] = { i } end end
        return out
    end
    local function play(s, m)
        local c = {}
        for i = 1, #E do c[i] = s.c[i] end
        local tri = makesTri(s.c, m[1], s.turn)
        c[m[1]] = s.turn
        return { c = c, turn = 3 - s.turn, ply = s.ply + 1, lost = tri and s.turn, tri = tri }
    end
    local function over(s) if s.lost then return 3 - s.lost end end
    -- safe lines left for each side: more room to wait is better
    local function eval(s)
        local safe = { 0, 0 }
        for i = 1, #E do
            if s.c[i] == 0 then
                for p = 1, 2 do if not makesTri(s.c, i, p) then safe[p] = safe[p] + 1 end end
            end
        end
        return (safe[1] - safe[2]) * 10
    end
    local function geom(w, h)
        local r = math.floor(math.min(w, h) * 0.38)
        return math.floor(w / 2), math.floor(h / 2), r
    end
    local function pt(k, cx, cy, r)
        local a = math.pi / 2 + (k - 1) * math.pi / 3
        return cx + math.floor(r * math.cos(a) + 0.5), cy - math.floor(r * math.sin(a) + 0.5)
    end
    local COL = { K.C.blue, K.C.red }
    D.run{
        app = "sim", title = "Sim", color = K.rgb(0x4A, 0x3A, 0x6A), on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1, 3 }, ai_depth = { 2, 30, 30 }, noise = 6,
        rules = "Sim was invented by the mathematician Gustavus Simmons in 1969. Six dots are joined by fifteen lines.\n\nTake turns colouring one uncoloured line in your colour (Blue starts). If you make a triangle whose three sides are all YOUR colour (with its corners on the dots), you lose. Triangles made where the lines cross in the middle don't count.\n\nThe game can't end in a draw: with six dots, someone must make a triangle (that's a famous bit of Ramsey theory). With perfect play the second player wins, but it's very easy to slip.\n\nTap a line to colour it. Lines that would make a triangle for the player to move are shown dashed in red.",
        new = function() local c = {} for i = 1, #E do c[i] = 0 end return { c = c, turn = 1, ply = 0 } end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s)
            local safe = 0
            for i = 1, #E do if s.c[i] == 0 and not makesTri(s.c, i, s.turn) then safe = safe + 1 end end
            return string.format("%d lines left · %d safe for %s", 15 - s.ply, safe, s.turn == 1 and "Blue" or "Red")
        end,
        result_text = function(s, r, ctx)
            local loser = s.lost == 1 and "Blue" or "Red"
            if ctx.mode() == 3 then return loser .. " made a triangle: " .. (r == 1 and "Blue" or "Red") .. " wins" end
            return ctx.human(r) and "You win! ★ The computer made a triangle" or "You made a triangle: the computer wins"
        end,
        paint = function(bb, x, y, w, h, s, ui)
            K.fill(bb, x, y, w, h, K.rgb(0xF6, 0xF4, 0xEE))
            local cx, cy, r = geom(w, h)
            cx, cy = x + cx, y + cy
            local lastE = ui.last and not ui.last.pass and ui.last[1]
            for i, e in ipairs(E) do
                local x1, y1 = pt(e[1], cx, cy, r)
                local x2, y2 = pt(e[2], cx, cy, r)
                local v = s.c[i]
                if v ~= 0 then
                    local hot = s.tri and (s.tri[1] == i or s.tri[2] == i or s.tri[3] == i)
                    K.line(bb, x1, y1, x2, y2, hot and 16 or 10, COL[v])
                    if i == lastE then K.line(bb, x1, y1, x2, y2, 4, K.C.yellow) end
                elseif not s.lost and makesTri(s.c, i, s.turn) then
                    -- dashed: a trap for the player to move
                    for k = 0, 9, 2 do
                        local ax, ay = x1 + (x2 - x1) * k / 10, y1 + (y2 - y1) * k / 10
                        local bx, by = x1 + (x2 - x1) * (k + 1) / 10, y1 + (y2 - y1) * (k + 1) / 10
                        K.line(bb, math.floor(ax), math.floor(ay), math.floor(bx), math.floor(by), 6, K.C.red)
                    end
                else
                    K.line(bb, x1, y1, x2, y2, 3, K.rgb(0xA8, 0xA8, 0xB0))
                end
            end
            for k = 1, 6 do
                local px, py = pt(k, cx, cy, r)
                K.circle(bb, px, py, 26, K.BLACK)
                K.circle(bb, px, py, 21, K.WHITE)
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cx, cy, r = geom(w, h)
            -- the nearest uncoloured line, within reach
            local best, bd
            for i, e in ipairs(E) do
                if s.c[i] == 0 then
                    local x1, y1 = pt(e[1], cx, cy, r)
                    local x2, y2 = pt(e[2], cx, cy, r)
                    local dx, dy = x2 - x1, y2 - y1
                    local t = math.max(0.08, math.min(0.92, ((tx - x1) * dx + (ty - y1) * dy) / (dx * dx + dy * dy)))
                    local px, py = x1 + t * dx, y1 + t * dy
                    local d = (tx - px) ^ 2 + (ty - py) ^ 2
                    if not bd or d < bd then best, bd = i, d end
                end
            end
            if best and bd < 60 * 60 then return { best } end
        end,
    }
end
