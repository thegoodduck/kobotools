-- Ninuki-renju: five in a row, or capture pairs (X O O X takes the two O stones)
local R = {}
local DIRS = { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }
local DIR8 = { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { -1, -1 }, { -1, 1 } }
R.DIRS, R.DIR8 = DIRS, DIR8
local function at(b, N, r, c) if r >= 1 and r <= N and c >= 1 and c <= N then return b[r][c] end return false end
R.at = at
function R.grid(N) local b = {} for r = 1, N do b[r] = {} end return b end
function R.copy(b, N) local o = {} for r = 1, N do local row = {} for c = 1, N do row[c] = b[r][c] end o[r] = row end return o end
function R.lineLen(b, N, r, c, p, d)
    local n = 1
    local rr, cc = r + d[1], c + d[2]
    while at(b, N, rr, cc) == p do n = n + 1; rr, cc = rr + d[1], cc + d[2] end
    rr, cc = r - d[1], c - d[2]
    while at(b, N, rr, cc) == p do n = n + 1; rr, cc = rr - d[1], cc - d[2] end
    return n
end
-- the pairs p would capture by playing (r, c): list of {r1,c1,r2,c2}
function R.captures(b, N, r, c, p)
    local o, out = 3 - p, {}
    for _, d in ipairs(DIR8) do
        if at(b, N, r + d[1], c + d[2]) == o and at(b, N, r + 2 * d[1], c + 2 * d[2]) == o and at(b, N, r + 3 * d[1], c + 3 * d[2]) == p then
            out[#out + 1] = { r + d[1], c + d[2], r + 2 * d[1], c + 2 * d[2] }
        end
    end
    return out
end
-- would a stone of p at (r, c) form a pair the opponent can take at once?
function R.exposed(b, N, r, c, p)
    local o, n = 3 - p, 0
    for _, d in ipairs(DIR8) do
        -- pattern (r,c) p, next p, then end; before (r,c) the ends: one o, one empty
        if at(b, N, r + d[1], c + d[2]) == p then
            local e1, e2 = at(b, N, r - d[1], c - d[2]), at(b, N, r + 2 * d[1], c + 2 * d[2])
            if (e1 == o and e2 == nil) or (e1 == nil and e2 == o) then n = n + 1 end
        end
    end
    return n
end
-- state: { b, n, turn, caps = {0,0}, placed, last, taken }
function R.new(N) return { b = R.grid(N), n = N, turn = 1, caps = { 0, 0 }, placed = 0 } end
function R.play(s, m)
    local N, p = s.n, s.turn
    local b = R.copy(s.b, N)
    b[m[1]][m[2]] = p
    local caps = { s.caps[1], s.caps[2] }
    local taken = {}
    for _, q in ipairs(R.captures(s.b, N, m[1], m[2], p)) do
        b[q[1]][q[2]], b[q[3]][q[4]] = nil, nil
        taken[#taken + 1] = { q[1], q[2] }; taken[#taken + 1] = { q[3], q[4] }
        caps[p] = caps[p] + 1
    end
    return { b = b, n = N, turn = 3 - p, caps = caps, placed = s.placed + 1, last = { m[1], m[2] }, taken = taken, goal = s.goal }
end
function R.over(s)
    local goal = s.goal or 5
    if s.last then
        local p = 3 - s.turn
        if s.caps[p] >= goal then return p end
        for _, d in ipairs(DIRS) do if R.lineLen(s.b, s.n, s.last[1], s.last[2], p, d) >= 5 then return p end end
    end
    for r = 1, s.n do for c = 1, s.n do if not s.b[r][c] then return nil end end end
    return 0
end
function R.moves(s)
    local out = {}
    for r = 1, s.n do for c = 1, s.n do if not s.b[r][c] then out[#out + 1] = { r, c } end end end
    return out
end

-- evaluation of a point for p: open windows of five, captures, and safety
local ATT = { [0] = 1, 5, 25, 120, 2000, 500000 }
local DEF = { [0] = 1, 4, 20, 100, 60000, 60000 }
function R.score(b, N, r, c, p, caps, goal)
    local o = 3 - p
    local sc = 0
    for _, d in ipairs(DIRS) do
        for off = 0, 4 do
            local sr, sc0 = r - d[1] * off, c - d[2] * off
            local er, ec = sr + d[1] * 4, sc0 + d[2] * 4
            if sr >= 1 and sr <= N and er >= 1 and er <= N and sc0 >= 1 and sc0 <= N and ec >= 1 and ec <= N then
                local mine, theirs = 0, 0
                for k = 0, 4 do
                    local v = b[sr + d[1] * k][sc0 + d[2] * k]
                    if v == p then mine = mine + 1 elseif v == o then theirs = theirs + 1 end
                end
                if theirs == 0 then sc = sc + ATT[mine] end
                if mine == 0 then sc = sc + DEF[theirs] end
            end
        end
    end
    goal = goal or 5
    local nc = #R.captures(b, N, r, c, p)
    if nc > 0 then
        sc = sc + nc * (caps[p] + nc >= goal and 1000000 or 600 + caps[p] * 400)
    end
    -- blocking a capture the opponent could make here
    local nd = #R.captures(b, N, r, c, o)
    if nd > 0 then sc = sc + nd * (caps[o] + nd >= goal and 200000 or 500 + caps[o] * 350) end
    sc = sc - R.exposed(b, N, r, c, p) * (450 + caps[o] * 300)
    return sc
end
local function near(b, N, r, c, k)
    for rr = math.max(1, r - k), math.min(N, r + k) do for cc = math.max(1, c - k), math.min(N, c + k) do if b[rr][cc] then return true end end end
    return false
end
function R.candidates(s, p, k)
    local b, N = s.b, s.n
    local list = {}
    for r = 1, N do for c = 1, N do if not b[r][c] and near(b, N, r, c, 2) then
        list[#list + 1] = { r, c, v = R.score(b, N, r, c, p, s.caps, s.goal) }
    end end end
    table.sort(list, function(a, z) return a.v > z.v end)
    while #list > k do list[#list] = nil end
    return list
end
-- the winning move for the side to play, if there is one
function R.winNow(s)
    for _, m in ipairs(R.candidates(s, s.turn, 12)) do
        if R.over(R.play(s, m)) == s.turn then return m end
    end
end
function R.ai(s, level)
    local N = s.n
    if s.placed == 0 then local m = math.ceil(N / 2) return { m, m } end
    local w = R.winNow(s)
    if w and (level >= 2 or math.random() < 0.7) then return { w[1], w[2] } end
    if level == 1 then
        local list = R.candidates(s, s.turn, 6)
        local m = list[math.random(math.min(#list, 3))]
        return { m[1], m[2] }
    end
    local K1 = level == 3 and 12 or 7
    local best, bv = nil, -math.huge
    for _, a in ipairs(R.candidates(s, s.turn, K1)) do
        local t = R.play(s, a)
        local v = a.v
        -- the opponent's best answer: an immediate win is fatal, otherwise weigh its value
        if R.winNow(t) then v = v - 5e7
        else
            local reps = R.candidates(t, t.turn, level == 3 and 5 or 1)
            if reps[1] then v = v - reps[1].v * 0.5 end
            if level == 3 then
                -- can the opponent answer with a double threat?
                for _, r2 in ipairs(reps) do
                    local t2 = R.play(t, r2)
                    local u2 = { b = t2.b, n = N, turn = t.turn, caps = t2.caps, placed = t2.placed, goal = t2.goal }
                    local n2 = 0
                    for _, m in ipairs(R.candidates(u2, t.turn, 8)) do
                        if R.over(R.play(u2, m)) == t.turn then n2 = n2 + 1; if n2 >= 2 then break end end
                    end
                    if n2 >= 2 and not R.winNow({ b = t2.b, n = N, turn = s.turn, caps = t2.caps, placed = t2.placed, goal = t2.goal }) then v = v - 2e6 break end
                end
                -- double threat: if after our move we have two different winning points, it is close to won
                local wins = 0
                local u = { b = t.b, n = N, turn = s.turn, caps = t.caps, placed = t.placed, goal = t.goal }
                for _, m in ipairs(R.candidates(u, s.turn, 10)) do
                    if R.over(R.play(u, m)) == s.turn then wins = wins + 1 end
                end
                if wins >= 2 then v = v + 3e6 end
            end
        end
        v = v + math.random() * (level == 2 and 60 or 1)
        if v > bv then bv, best = v, { a[1], a[2] } end
    end
    return best or R.moves(s)[1]
end
return R
