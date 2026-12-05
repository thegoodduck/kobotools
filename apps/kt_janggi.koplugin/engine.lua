-- Janggi (Korean chess) rules: 9 files × 10 ranks, palaces with diagonals, no river.
-- Pieces: side * 10 + kind. Side 1 = Cho (bottom, moves first), 2 = Han (top).
local E = {}
local R, C = 10, 9
local GEN, GUARD, ELE, HORSE, CHAR, CANNON, SOLD = 1, 2, 3, 4, 5, 6, 7
E.R, E.C = R, C
E.GEN, E.GUARD, E.ELE, E.HORSE, E.CHAR, E.CANNON, E.SOLD = GEN, GUARD, ELE, HORSE, CHAR, CANNON, SOLD
-- traditional points (Han adds 1.5 as the second player)
E.POINTS = { 0, 3, 3, 5, 13, 7, 2 }
local VAL = { 10000, 300, 300, 500, 1300, 700, 200 }
E.VAL = VAL
local function side(v) return v and math.floor(v / 10) end
local function kind(v) return v % 10 end
E.side, E.kind = side, kind
local function onBoard(r, c) return r >= 1 and r <= R and c >= 1 and c <= C end
-- palace: 1 = bottom (Cho's), 2 = top (Han's), nil outside
local function palace(r, c)
    if c < 4 or c > 6 then return nil end
    if r >= 8 then return 1 end
    if r <= 3 then return 2 end
end
E.palace = palace
local function isCenter(r, c) return c == 5 and (r == 2 or r == 9) end
-- a one-step diagonal along a palace line: both points in the same palace, one of them its centre
local function diagStep(r1, c1, r2, c2)
    local p = palace(r1, c1)
    return p and p == palace(r2, c2) and (isCenter(r1, c1) or isCenter(r2, c2))
end
E.diagStep = diagStep
local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
local DIAG = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }

-- pseudo-legal moves of the piece at r, c (own general may be left in check)
function E.pieceMoves(b, r, c, out)
    local v = b[r][c]
    local s, k = side(v), kind(v)
    local function add(tr, tc)
        if not onBoard(tr, tc) then return end
        local t = b[tr][tc]
        if t and side(t) == s then return end
        out[#out + 1] = { r, c, tr, tc, cap = t and VAL[kind(t)] or nil }
    end
    if k == GEN or k == GUARD then
        for _, d in ipairs(ORTH) do if palace(r + d[1], c + d[2]) == s then add(r + d[1], c + d[2]) end end
        for _, d in ipairs(DIAG) do if diagStep(r, c, r + d[1], c + d[2]) and palace(r, c) == s then add(r + d[1], c + d[2]) end end
    elseif k == HORSE then
        for _, d in ipairs(ORTH) do
            local lr, lc = r + d[1], c + d[2]
            if onBoard(lr, lc) and not b[lr][lc] then
                if d[1] ~= 0 then add(r + 2 * d[1], c - 1); add(r + 2 * d[1], c + 1)
                else add(r - 1, c + 2 * d[2]); add(r + 1, c + 2 * d[2]) end
            end
        end
    elseif k == ELE then
        for _, d in ipairs(ORTH) do
            local r1, c1 = r + d[1], c + d[2]
            if onBoard(r1, c1) and not b[r1][c1] then
                for _, sg in ipairs({ -1, 1 }) do
                    local e1, e2 = d[1] == 0 and sg or 0, d[2] == 0 and sg or 0
                    local r2, c2 = r + 2 * d[1] + e1, c + 2 * d[2] + e2
                    if onBoard(r2, c2) and not b[r2][c2] then add(r + 3 * d[1] + 2 * e1, c + 3 * d[2] + 2 * e2) end
                end
            end
        end
    elseif k == CHAR then
        for _, d in ipairs(ORTH) do
            local tr, tc = r + d[1], c + d[2]
            while onBoard(tr, tc) do
                local t = b[tr][tc]
                add(tr, tc)
                if t then break end
                tr, tc = tr + d[1], tc + d[2]
            end
        end
        if palace(r, c) then
            for _, d in ipairs(DIAG) do
                local pr, pc, tr, tc = r, c, r + d[1], c + d[2]
                while diagStep(pr, pc, tr, tc) do
                    local t = b[tr][tc]
                    add(tr, tc)
                    if t then break end
                    pr, pc, tr, tc = tr, tc, tr + d[1], tc + d[2]
                end
            end
        end
    elseif k == CANNON then
        -- moves and captures only by jumping exactly one piece, which may not be a cannon; never takes a cannon
        local function ray(dr, dc, diag)
            local pr, pc, tr, tc = r, c, r + dr, c + dc
            local screen = false
            while true do
                if diag then if not diagStep(pr, pc, tr, tc) then return end
                elseif not onBoard(tr, tc) then return end
                local t = b[tr][tc]
                if not screen then
                    if t then
                        if kind(t) == CANNON then return end
                        screen = true
                    end
                else
                    if not t then add(tr, tc)
                    else
                        if side(t) ~= s and kind(t) ~= CANNON then add(tr, tc) end
                        return
                    end
                end
                pr, pc, tr, tc = tr, tc, tr + dr, tc + dc
            end
        end
        for _, d in ipairs(ORTH) do ray(d[1], d[2], false) end
        if palace(r, c) then for _, d in ipairs(DIAG) do ray(d[1], d[2], true) end end
    elseif k == SOLD then
        local f = s == 1 and -1 or 1
        add(r + f, c); add(r, c - 1); add(r, c + 1)
        for _, dc in ipairs({ -1, 1 }) do if diagStep(r, c, r + f, c + dc) then add(r + f, c + dc) end end
    end
    return out
end

function E.genPos(b, s)
    local p0, p1 = s == 1 and 8 or 1, s == 1 and 10 or 3
    for r = p0, p1 do for c = 4, 6 do if b[r][c] == s * 10 + GEN then return r, c end end end
end
function E.inCheck(b, s)
    local gr, gc = E.genPos(b, s)
    if not gr then return true end
    local o = 3 - s
    local buf = {}
    for r = 1, R do
        local row = b[r]
        for c = 1, C do
            local v = row[c]
            if v and side(v) == o then
                for i = #buf, 1, -1 do buf[i] = nil end
                E.pieceMoves(b, r, c, buf)
                for _, m in ipairs(buf) do if m[3] == gr and m[4] == gc then return true end end
            end
        end
    end
    return false
end
function E.legalFrom(b, r, c)
    local s = side(b[r][c])
    local out = {}
    for _, m in ipairs(E.pieceMoves(b, r, c, {})) do
        local from, to = b[m[1]][m[2]], b[m[3]][m[4]]
        b[m[3]][m[4]], b[m[1]][m[2]] = from, nil
        local bad = E.inCheck(b, s)
        b[m[1]][m[2]], b[m[3]][m[4]] = from, to
        if not bad then out[#out + 1] = m end
    end
    return out
end
-- all legal moves for the side to move (a pass is added by the caller)
function E.allMoves(b, s)
    local out = {}
    for r = 1, R do for c = 1, C do
        local v = b[r][c]
        if v and side(v) == s then for _, m in ipairs(E.legalFrom(b, r, c)) do out[#out + 1] = m end end
    end end
    return out
end
-- start position; layout: "mssm" (horse, elephant, elephant, horse from the left) etc. for each side
function E.setup(cho, han)
    local b = {}
    for r = 1, R do b[r] = {} end
    local function back(row, s, lay)
        local hs = { m = HORSE, s = ELE }
        b[row][1], b[row][9] = s * 10 + CHAR, s * 10 + CHAR
        b[row][2] = s * 10 + hs[lay:sub(1, 1)]; b[row][3] = s * 10 + hs[lay:sub(2, 2)]
        b[row][7] = s * 10 + hs[lay:sub(3, 3)]; b[row][8] = s * 10 + hs[lay:sub(4, 4)]
        b[row][4], b[row][6] = s * 10 + GUARD, s * 10 + GUARD
    end
    back(10, 1, cho or "msms"); back(1, 2, han or "msms")
    b[9][5], b[2][5] = 10 + GEN, 20 + GEN
    b[8][2], b[8][8], b[3][2], b[3][8] = 16, 16, 26, 26
    for c = 1, 9, 2 do b[7][c] = 17; b[4][c] = 27 end
    return b
end
function E.points(b)
    local p = { 0, 1.5 }
    for r = 1, R do for c = 1, C do
        local v = b[r][c]
        if v then p[side(v)] = p[side(v)] + E.POINTS[kind(v)] end
    end end
    return p
end
return E
