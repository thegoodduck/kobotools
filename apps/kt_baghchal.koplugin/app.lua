-- Bagh-Chal: Tigers and goats from Nepal: 4 tigers hunt by jumping, 20 goats try to hem them in. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    local N, GOATS, WIN = 5, 20, 5
    local GOAT, TIGER = 1, 2
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local DIAG = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
    local function on(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    -- every point links to its orthogonal neighbours; points with r + c even also link diagonally
    local function dirs(r, c)
        if (r + c) % 2 == 0 then return ORTH, DIAG end
        return ORTH
    end
    local function each(r, c, f)
        local a, b = dirs(r, c)
        for _, d in ipairs(a) do f(d) end
        if b then for _, d in ipairs(b) do f(d) end end
    end
    local function tigerMoves(b, r, c, out)
        each(r, c, function(d)
            local r1, c1 = r + d[1], c + d[2]
            if not on(r1, c1) then return end
            if not b[r1][c1] then out[#out + 1] = { r, c, r1, c1 }
            elseif b[r1][c1] == GOAT then
                local r2, c2 = r1 + d[1], c1 + d[2]
                if on(r2, c2) and not b[r2][c2] then out[#out + 1] = { r, c, r2, c2, jump = { r1, c1 }, cap = 1 } end
            end
        end)
        return out
    end
    local function moves(s)
        local b, out = s.b, {}
        if s.turn == GOAT then
            if s.placed < GOATS then
                for r = 1, N do for c = 1, N do if not b[r][c] then out[#out + 1] = { 0, 0, r, c, place = true } end end end
            else
                for r = 1, N do for c = 1, N do
                    if b[r][c] == GOAT then
                        each(r, c, function(d)
                            local r1, c1 = r + d[1], c + d[2]
                            if on(r1, c1) and not b[r1][c1] then out[#out + 1] = { r, c, r1, c1 } end
                        end)
                    end
                end end
            end
        else
            for r = 1, N do for c = 1, N do if b[r][c] == TIGER then tigerMoves(b, r, c, out) end end end
        end
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        local n = { b = b, placed = s.placed, captured = s.captured, turn = 3 - s.turn, ply = s.ply + 1 }
        if m.place then b[m[3]][m[4]] = GOAT; n.placed = s.placed + 1
        else
            b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = nil
            if m.jump then b[m.jump[1]][m.jump[2]] = nil; n.captured = s.captured + 1 end
        end
        return n
    end
    local function eval(s) -- + good for the goats
        local b = s.b
        local mob, caps, trapped = 0, 0, 0
        for r = 1, N do for c = 1, N do
            if b[r][c] == TIGER then
                local t = tigerMoves(b, r, c, {})
                mob = mob + #t
                if #t == 0 then trapped = trapped + 1 end
                for _, m in ipairs(t) do if m.jump then caps = caps + 1 end end
            end
        end end
        local e = -s.captured * 500 - mob * 12 - caps * 90 + trapped * 120
        -- goats on the edge are harder to jump
        for r = 1, N do for c = 1, N do
            if b[r][c] == GOAT and (r == 1 or r == N or c == 1 or c == N) then e = e + 6 end
        end end
        return e
    end
    local function newState()
        local b = D.grid(N, N, nil)
        b[1][1], b[1][N], b[N][1], b[N][N] = TIGER, TIGER, TIGER, TIGER
        return { b = b, placed = 0, captured = 0, turn = GOAT, ply = 0 }
    end
    local function over(s)
        if s.captured >= WIN then return TIGER end
        if s.ply >= 250 then return 0 end
    end
    -- ENGINE END
    local function geom(w, h)
        local side = math.min(w, h - 60) - 230
        local cell = math.floor(side / (N - 1))
        local ox = math.floor((w - cell * (N - 1)) / 2)
        local oy = 60 + math.floor((h - 60 - cell * (N - 1)) / 2)
        return cell, ox, oy
    end
    local BOARD, LINE = K.rgb(0xEC, 0xDF, 0xC0), K.rgb(0x5A, 0x46, 0x2A)
    local function drawTiger(bb, cx, cy, r, hi)
        K.circle(bb, cx, cy, r + 4, hi or K.BLACK)
        K.circle(bb, cx, cy, r, K.C.orange)
        for _, sd in ipairs({ -1, 1 }) do -- whisker stripes on both cheeks
            for k = -1, 1 do
                local yy = cy + math.floor(k * r * 0.32)
                local xa, xb = cx + sd * math.floor(r * 0.92), cx + sd * math.floor(r * 0.58)
                K.line(bb, math.min(xa, xb), yy, math.max(xa, xb), yy, 6, K.BLACK)
            end
        end
        K.circle(bb, cx - math.floor(r * 0.25), cy - math.floor(r * 0.22), math.max(4, math.floor(r * 0.11)), K.BLACK)
        K.circle(bb, cx + math.floor(r * 0.25), cy - math.floor(r * 0.22), math.max(4, math.floor(r * 0.11)), K.BLACK)
        K.circle(bb, cx, cy + math.floor(r * 0.25), math.max(5, math.floor(r * 0.15)), K.rgb(0x60, 0x20, 0x10))
    end
    local function drawGoat(bb, cx, cy, r, hi)
        K.circle(bb, cx, cy, r + 4, hi or K.BLACK)
        K.circle(bb, cx, cy, r, K.WHITE)
        K.circle(bb, cx, cy + math.floor(r * 0.15), math.floor(r * 0.42), K.rgb(0xD8, 0xD0, 0xC0))
        K.line(bb, cx - math.floor(r * 0.35), cy - math.floor(r * 0.25), cx - math.floor(r * 0.6), cy - math.floor(r * 0.7), 5, K.BLACK)
        K.line(bb, cx + math.floor(r * 0.35), cy - math.floor(r * 0.25), cx + math.floor(r * 0.6), cy - math.floor(r * 0.7), 5, K.BLACK)
    end
    D.run{
        app = "baghchal", title = "Bagh-Chal", color = K.C.orange, on_close = on_close, square = false,
        names = { "Goats", "Tigers" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 30, 30 }, noise = 60,
        order = function(s, m) return (m.cap or 0) * 100 end,
        rules = "Four tigers start in the corners. The goats come in one at a time: there are 20, and the goats move first.\n\n"
            .. "Goats: while any are left to place, a turn is placing one on any empty point. Once all 20 are on the board, a turn is moving one goat along a line to a neighbouring empty point.\n\n"
            .. "Tigers: move along a line to a neighbouring empty point, or capture a goat by jumping over it in a straight line to the empty point right behind it (like draughts, one jump per turn).\n\n"
            .. "Lines: every point links up, down, left and right; every other point also links diagonally (follow the drawn lines).\n\n"
            .. "The tigers win by capturing 5 goats. The goats win when no tiger can move. Playing the goats against the computer is the harder, more interesting side.",
        new = newState,
        moves = moves,
        play = play,
        over = over,
        eval = eval,
        status = function(s)
            local left = GOATS - s.placed
            return (left > 0 and (left .. " goats to place · ") or "") .. "captured " .. s.captured .. "/" .. WIN
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            local function pt(r, c) return x + ox + (c - 1) * cell, y + oy + (r - 1) * cell end
            K.fill(bb, x, y, w, h, K.WHITE)
            local x1, y1 = pt(1, 1)
            local span = cell * (N - 1)
            local mg = math.floor(cell * 0.3) + 30
            K.rbox(bb, x1 - mg, y1 - mg, span + 2 * mg, span + 2 * mg, BOARD, LINE, 3, 20)
            for i = 1, N do
                local ax, ay = pt(i, 1)
                K.fill(bb, ax, ay - 2, span, 4, LINE)
                local bx2, by2 = pt(1, i)
                K.fill(bb, bx2 - 2, by2, 4, span, LINE)
            end
            -- diagonals through the even points
            K.line(bb, x1, y1, x1 + span, y1 + span, 4, LINE)
            K.line(bb, x1 + span, y1, x1, y1 + span, 4, LINE)
            local half = span / 2
            K.line(bb, x1 + half, y1, x1 + span, y1 + half, 4, LINE)
            K.line(bb, x1 + span, y1 + half, x1 + half, y1 + span, 4, LINE)
            K.line(bb, x1 + half, y1 + span, x1, y1 + half, 4, LINE)
            K.line(bb, x1, y1 + half, x1 + half, y1, 4, LINE)
            -- the goat pen: goats still to place, in a row above the board
            local left = GOATS - s.placed
            for i = 1, left do
                local gx = x + math.floor(w / 2) + math.floor((i - (left + 1) / 2) * 44)
                K.circle(bb, gx, y + 30, 17, K.BLACK); K.circle(bb, gx, y + 30, 14, K.WHITE)
            end
            for i = 1, s.captured do K.circle(bb, x + 40 + (i - 1) * 44, y + h - 30, 16, K.C.red) end
            if s.captured > 0 then K.drawTextL(bb, "captured", 22, x + 40 + s.captured * 44, y + h - 46, K.C.red) end
            local legal = {}
            if ui.sel then
                for _, m in ipairs(moves(s)) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] then legal[m[3] * 8 + m[4]] = m.jump and true or false end end
            end
            local rad = math.floor(cell * 0.3)
            local last = ui.last
            for r = 1, N do for c = 1, N do
                local cx, cy = pt(r, c)
                local v = s.b[r][c]
                local lastSq = last and not last.pass and ((not last.place and last[1] == r and last[2] == c) or (last[3] == r and last[4] == c))
                if lastSq then K.circle(bb, cx, cy, rad + 14, K.C.purple, 5) end
                if last and last.jump and last.jump[1] == r and last.jump[2] == c then
                    K.line(bb, cx - 18, cy - 18, cx + 18, cy + 18, 6, K.C.red); K.line(bb, cx + 18, cy - 18, cx - 18, cy + 18, 6, K.C.red)
                end
                local hi = ui.sel and ui.sel[1] == r and ui.sel[2] == c and K.C.yellow or nil
                if v == TIGER then drawTiger(bb, cx, cy, rad, hi)
                elseif v == GOAT then drawGoat(bb, cx, cy, rad, hi)
                else K.circle(bb, cx, cy, 9, LINE) end
                local l = legal[r * 8 + c]
                if l ~= nil then
                    if l then D.mark(K, bb, cx, cy, rad, K.C.red) else D.dot(K, bb, cx, cy, 18, K.C.green) end
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cell + 0.5) + 1
            local r = math.floor((ty - oy) / cell + 0.5) + 1
            if not on(r, c) then return end
            local ms = moves(s)
            if s.turn == GOAT and s.placed < GOATS then
                for _, m in ipairs(ms) do if m[3] == r and m[4] == c then return m end end
                return
            end
            if ui.sel then
                for _, m in ipairs(ms) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c then return m end end
            end
            if s.b[r][c] == s.turn then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
    }
end
