-- Lasca rules: 7×7 checkers where captured men stay on the board, under the column that jumped them.
-- A column is a string, top piece first: w/r soldiers, W/R officers. Player 1 = White (moves up), 2 = Red (moves down).
local R = {}
R.N = 7
local N = 7
local OWN = { w = 1, W = 1, r = 2, R = 2 }
R.OWN = OWN
local function onBoard(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
local function dirs(top)
    if top == "W" or top == "R" then return { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } } end
    if top == "w" then return { { -1, -1 }, { -1, 1 } } end
    return { { 1, -1 }, { 1, 1 } }
end
local function lastRow(p) return p == 1 and 1 or N end
local function promote(col, r)
    local t = col:sub(1, 1)
    if (t == "w" and r == 1) or (t == "r" and r == N) then return t:upper() .. col:sub(2), true end
    return col, false
end
R.promote = promote

function R.new()
    local b = {}
    for r = 1, N do
        b[r] = {}
        for c = 1, N do
            b[r][c] = ""
            if (r + c) % 2 == 0 then
                if r <= 3 then b[r][c] = "r" elseif r >= 5 then b[r][c] = "w" end
            end
        end
    end
    return { b = b, turn = 1, ply = 0 }
end

-- capture sequences from (r, c); the board is changed while searching and put back
local function jumps(b, r, c, col, path, hit, out)
    local p = OWN[col:sub(1, 1)]
    local found = false
    for _, d in ipairs(dirs(col:sub(1, 1))) do
        local mr, mc, lr, lc = r + d[1], c + d[2], r + 2 * d[1], c + 2 * d[2]
        if onBoard(lr, lc) and b[lr][lc] == "" and b[mr][mc] ~= "" and OWN[b[mr][mc]:sub(1, 1)] == 3 - p and not hit[mr * 8 + mc] then
            found = true
            local mid = b[mr][mc]
            local ncol, promoted = promote(col .. mid:sub(1, 1), lr)
            b[mr][mc] = mid:sub(2)
            hit[mr * 8 + mc] = true
            path[#path + 1] = { lr, lc }
            local more = false
            if not promoted then more = jumps(b, lr, lc, ncol, path, hit, out) end
            if not more then
                local cp = {}
                for i, q in ipairs(path) do cp[i] = { q[1], q[2] } end
                out[#out + 1] = { path = cp, n = #cp - 1 }
            end
            path[#path] = nil
            hit[mr * 8 + mc] = nil
            b[mr][mc] = mid
        end
    end
    return found
end

function R.moves(s)
    local b, p = s.b, s.turn
    local caps, steps = {}, {}
    for r = 1, N do for c = 1, N do
        local col = b[r][c]
        if col ~= "" and OWN[col:sub(1, 1)] == p then
            b[r][c] = ""
            jumps(b, r, c, col, { { r, c } }, {}, caps)
            b[r][c] = col
            if #caps == 0 then
                for _, d in ipairs(dirs(col:sub(1, 1))) do
                    local tr, tc = r + d[1], c + d[2]
                    if onBoard(tr, tc) and b[tr][tc] == "" then steps[#steps + 1] = { path = { { r, c }, { tr, tc } }, n = 0 } end
                end
            end
        end
    end end
    -- taking is compulsory
    if #caps > 0 then return caps end
    return steps
end

function R.play(s, m)
    local b = {}
    for r = 1, N do b[r] = {} for c = 1, N do b[r][c] = s.b[r][c] end end
    local fr, fc = m.path[1][1], m.path[1][2]
    local col = b[fr][fc]
    b[fr][fc] = ""
    local r, c = fr, fc
    for i = 2, #m.path do
        local tr, tc = m.path[i][1], m.path[i][2]
        if math.abs(tr - r) == 2 then
            local mr, mc = (r + tr) / 2, (c + tc) / 2
            col = col .. b[mr][mc]:sub(1, 1)
            b[mr][mc] = b[mr][mc]:sub(2)
        end
        col = promote(col, tr)
        r, c = tr, tc
    end
    b[r][c] = col
    return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
end

function R.over(s)
    if s.ply >= 300 then return 0 end
end

-- material from White's side: what each player controls, prisoners held count for their captor
function R.eval(s)
    local v = 0
    for r = 1, N do for c = 1, N do
        local col = s.b[r][c]
        if col ~= "" then
            local top = col:sub(1, 1)
            local p = OWN[top]
            local sgn = p == 1 and 1 or -1
            local val = (top == "W" or top == "R") and 30 or 10
            if top == "w" then val = val + (N - r) elseif top == "r" then val = val + (r - 1) end
            v = v + sgn * val
            for k = 2, #col do
                local q = col:sub(k, k)
                -- own men underneath are reserves (+4); enemy men underneath are prisoners (+6)
                v = v + sgn * (OWN[q] == p and 4 or 6)
            end
        end
    end end
    return v
end

function R.count(s)
    local n = { 0, 0 }
    for r = 1, N do for c = 1, N do
        local col = s.b[r][c]
        if col ~= "" then local p = OWN[col:sub(1, 1)] n[p] = n[p] + 1 end
    end end
    return n
end
return R
