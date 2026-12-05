-- Dara rules: a 5×6 board, 12 pieces each. Drop them all (no lines of three while dropping),
-- then step pieces; a move that makes exactly three in a row takes any enemy piece.
local R = {}
local NR, NC = 5, 6
R.NR, R.NC = NR, NC
local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local function onBoard(r, c) return r >= 1 and r <= NR and c >= 1 and c <= NC end
-- does the piece at (r, c) sit in a line of exactly three (across or down)?
local function three(b, r, c)
    local p = b[r][c]
    if p == 0 then return false end
    for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
        local n = 1
        local rr, cc = r + d[1], c + d[2]
        while onBoard(rr, cc) and b[rr][cc] == p do n = n + 1; rr, cc = rr + d[1], cc + d[2] end
        rr, cc = r - d[1], c - d[2]
        while onBoard(rr, cc) and b[rr][cc] == p do n = n + 1; rr, cc = rr - d[1], cc - d[2] end
        if n == 3 then return true end
    end
    return false
end
-- a run of four or more through (r, c)
local function tooLong(b, r, c)
    local p = b[r][c]
    for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
        local n = 1
        local rr, cc = r + d[1], c + d[2]
        while onBoard(rr, cc) and b[rr][cc] == p do n = n + 1; rr, cc = rr + d[1], cc + d[2] end
        rr, cc = r - d[1], c - d[2]
        while onBoard(rr, cc) and b[rr][cc] == p do n = n + 1; rr, cc = rr - d[1], cc - d[2] end
        if n >= 4 then return true end
    end
    return false
end
R.three = three

function R.new()
    local b = {}
    for r = 1, NR do b[r] = {} for c = 1, NC do b[r][c] = 0 end end
    return { b = b, turn = 1, ply = 0, hand = { 12, 12 }, n = { 12, 12 }, quiet = 0 }
end

function R.moves(s)
    local b, p = s.b, s.turn
    local out = {}
    if s.hand[p] > 0 then
        local any = {}
        for r = 1, NR do for c = 1, NC do
            if b[r][c] == 0 then
                b[r][c] = p
                local bad = three(b, r, c) or tooLong(b, r, c)
                b[r][c] = 0
                if not bad then out[#out + 1] = { r, c, drop = true } end
                any[#any + 1] = { r, c, drop = true }
            end
        end end
        -- no clean square left: any square will do
        if #out == 0 then return any end
        return out
    end
    for r = 1, NR do for c = 1, NC do
        if b[r][c] == p then
            for _, d in ipairs(DIRS) do
                local tr, tc = r + d[1], c + d[2]
                if onBoard(tr, tc) and b[tr][tc] == 0 then
                    b[r][c], b[tr][tc] = 0, p
                    local made = three(b, tr, tc)
                    local long = tooLong(b, tr, tc)
                    b[r][c], b[tr][tc] = p, 0
                    if not long then
                        if made then
                            for er = 1, NR do for ec = 1, NC do
                                if b[er][ec] == 3 - p then out[#out + 1] = { r, c, tr, tc, take = { er, ec } } end
                            end end
                        else
                            out[#out + 1] = { r, c, tr, tc }
                        end
                    end
                end
            end
        end
    end end
    return out
end

function R.play(s, m)
    local b = {}
    for r = 1, NR do b[r] = {} for c = 1, NC do b[r][c] = s.b[r][c] end end
    local p = s.turn
    local t = { b = b, turn = 3 - p, ply = s.ply + 1, hand = { s.hand[1], s.hand[2] }, n = { s.n[1], s.n[2] }, quiet = s.quiet + 1 }
    if m.drop then
        b[m[1]][m[2]] = p
        t.hand[p] = t.hand[p] - 1
        t.quiet = 0
        return t
    end
    b[m[1]][m[2]], b[m[3]][m[4]] = 0, p
    if m.take then b[m.take[1]][m.take[2]] = 0; t.n[3 - p] = t.n[3 - p] - 1; t.quiet = 0 end
    return t
end

function R.over(s)
    if s.hand[1] + s.hand[2] > 0 then return end
    if s.n[1] < 3 then return 2 end
    if s.n[2] < 3 then return 1 end
    if s.quiet >= 80 then
        if s.n[1] == s.n[2] then return 0 end
        return s.n[1] > s.n[2] and 1 or 2
    end
end

-- from player 1's side: pieces, and two-in-a-rows with an empty square a step away
function R.eval(s)
    local v = (s.n[1] - s.n[2]) * 100
    local b = s.b
    for r = 1, NR do for c = 1, NC do
        local x = b[r][c]
        if x ~= 0 then
            local sgn = x == 1 and 1 or -1
            for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                local r2, c2 = r + d[1], c + d[2]
                if onBoard(r2, c2) and b[r2][c2] == x then v = v + sgn * 6 end
            end
        else
            -- an empty square where either side could complete a three by stepping in
            for _, p in ipairs({ 1, 2 }) do
                local near = false
                for _, d in ipairs(DIRS) do
                    local nr, nc = r + d[1], c + d[2]
                    if onBoard(nr, nc) and b[nr][nc] == p then near = true end
                end
                if near then
                    b[r][c] = p
                    if three(b, r, c) then v = v + (p == 1 and 10 or -10) end
                    b[r][c] = 0
                end
            end
        end
    end end
    return v
end
return R
