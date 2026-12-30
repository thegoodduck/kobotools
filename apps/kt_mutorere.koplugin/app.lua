-- Mū tōrere: the Māori game on an eight-pointed star; block your opponent so they cannot move
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    -- points 1..8 round the star (kewai), 0 is the centre (pūtahi)
    local function nb(k, d) return (k - 1 + d) % 8 + 1 end
    local function moves(s)
        local out, p, o = {}, s.turn, 3 - s.turn
        for k = 1, 8 do
            if s.b[k] == p then
                for _, d in ipairs({ -1, 1 }) do
                    local t = nb(k, d)
                    if s.b[t] == 0 then out[#out + 1] = { k, t } end
                end
                -- to the centre only from beside an opponent's piece
                if s.b[0] == 0 and (s.b[nb(k, -1)] == o or s.b[nb(k, 1)] == o) then out[#out + 1] = { k, 0 } end
            end
        end
        if s.b[0] == p then
            for k = 1, 8 do if s.b[k] == 0 then out[#out + 1] = { 0, k } end end
        end
        return out
    end
    local function play(s, m)
        local b = {}
        for k = 0, 8 do b[k] = s.b[k] end
        b[m[2]], b[m[1]] = b[m[1]], 0
        return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
    end
    local LIMIT = 80
    local function over(s)
        if #moves(s) == 0 then return 3 - s.turn end
        if s.ply >= LIMIT then return 0 end
    end
    local function mob(s, p)
        local t = { b = s.b, turn = p, ply = s.ply }
        return #moves(t)
    end
    local function eval(s) return (mob(s, 1) - mob(s, 2)) * 10 end
    local function newState()
        local b = { [0] = 0 }
        for k = 1, 4 do b[k] = 1 end
        for k = 5, 8 do b[k] = 2 end
        return { b = b, turn = 1, ply = 0 }
    end
    -- ENGINE END
    local COL = { K.BLACK, K.WHITE }
    local function pos(k, w, h)
        local cx, cy = math.floor(w / 2), math.floor(h / 2)
        local R = math.floor(math.min(w, h) * 0.38)
        if k == 0 then return cx, cy end
        local a = (k - 1) * math.pi / 4 - math.pi / 2
        return cx + math.floor(R * math.cos(a) + 0.5), cy + math.floor(R * math.sin(a) + 0.5)
    end
    D.run{
        app = "mutorere", title = "Mū tōrere", color = K.rgb(0x5A, 0x3A, 0x2A), on_close = on_close,
        names = { "Black", "White" }, ai = "ab", ai_time = { 0.3, 1, 2.5 }, ai_depth = { 2, 8, 40 }, noise = 30,
        rules = "A Māori game from Aotearoa New Zealand, played on an eight-pointed star.\n\nEach player has four pieces, starting on four neighbouring points of the star. The centre (the pūtahi) starts empty.\n\nOn your turn move one piece to an empty spot:\n• along the rim to a neighbouring point;\n• from a point into the centre, but only if that piece is next to one of your opponent's pieces;\n• from the centre out to any empty point.\n\nThere is only ever one empty spot, so every move is forced to some degree. If you cannot move, you lose. After " .. LIMIT .. " moves in all the game is a draw.\n\nTap a piece next to the empty spot (or the piece in the centre) to move it there.",
        new = newState,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("move %d of %d", s.ply + 1, LIMIT) end,
        result_text = function(s, r)
            if r == 0 then return "Nobody is blocked after " .. LIMIT .. " moves: a draw" end
            return (r == 1 and "Black" or "White") .. " wins: " .. (r == 1 and "White" or "Black") .. " can't move"
        end,
        paint = function(bb, x, y, w, h, s, ui)
            K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xD8, 0xB8))
            local cx, cy = pos(0, w, h)
            local legal = {}
            for _, m in ipairs(moves(s)) do legal[m[1]] = true end
            -- the star: rim and spokes
            for k = 1, 8 do
                local ax, ay = pos(k, w, h)
                local bx, by = pos(nb(k, 1), w, h)
                K.line(bb, x + ax, y + ay, x + bx, y + by, 6, K.rgb(0x6A, 0x4A, 0x2A))
                K.line(bb, x + cx, y + cy, x + ax, y + ay, 6, K.rgb(0x6A, 0x4A, 0x2A))
            end
            local rad = math.floor(math.min(w, h) * 0.07)
            for k = 0, 8 do
                local px, py = pos(k, w, h)
                K.circle(bb, x + px, y + py, rad + 6, K.rgb(0xC8, 0xB0, 0x88))
                local v = s.b[k]
                if v ~= 0 then
                    D.stone(K, bb, x + px, y + py, rad, COL[v])
                    if legal[k] and ui and not ui.thinking then K.circle(bb, x + px, y + py, math.floor(rad * 0.3), K.C.green) end
                end
                if ui and ui.last and (ui.last[2] == k) then K.circle(bb, x + px, y + py, math.floor(rad * 0.22), K.C.red) end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local rad = math.floor(math.min(w, h) * 0.09)
            for k = 0, 8 do
                local px, py = pos(k, w, h)
                if (tx - px) ^ 2 + (ty - py) ^ 2 <= rad * rad then
                    -- there is one empty spot, so a piece has at most one move… except from the centre
                    local list = {}
                    for _, m in ipairs(moves(s)) do if m[1] == k then list[#list + 1] = m end end
                    if #list == 1 then return list[1] end
                    return
                end
            end
        end,
    }
end
