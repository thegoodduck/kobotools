-- Peg Solitaire rules: board shapes (33 and 37 holes), jumps, and that both starting positions
-- can really be won: a full solution is replayed with the app's own jump rule. The mod-3
-- colouring test also shows why the European board must not start with the centre empty.
-- Run: luajit apps/kt_pegsol.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_pegsol.koplugin/app.lua",
    { "N", "valid", "newBoard", "countPegs", "canJump", "anyMoves", "perfect", "START", "FINISH" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local function holes(v) local k = 0 for r = 1, 7 do for c = 1, 7 do if E.valid(v, r, c) then k = k + 1 end end end return k end
check(holes("english") == 33, "English board has 33 holes")
check(holes("european") == 37, "European board has 37 holes")
check(E.countPegs(E.newBoard("english")) == 32 and E.countPegs(E.newBoard("european")) == 36, "one hole empty at the start")
check(E.newBoard("english")[4][4] == 2, "English starts with the centre empty")
check(not E.valid("english", 2, 2) and E.valid("european", 2, 2) and not E.valid("european", 1, 2), "corner shapes")

-- the colouring invariant: which holes can hold the last peg from a start position
local function finals(v, g)
    local function counts(f)
        local c = { 0, 0, 0 }
        for r = 1, 7 do for cc = 1, 7 do if g[r][cc] == 1 then local k = f(r, cc) % 3 + 1; c[k] = c[k] + 1 end end end
        return c
    end
    local fs = { function(r, c) return r + c end, function(r, c) return r - c + 9 end }
    local out = {}
    for r = 1, 7 do for c = 1, 7 do if E.valid(v, r, c) then
        local ok = true
        for _, f in ipairs(fs) do
            local cnt, fin = counts(f), { 0, 0, 0 }
            fin[f(r, c) % 3 + 1] = 1
            for i = 1, 3 do for j = i + 1, 3 do if (cnt[i] + cnt[j]) % 2 ~= (fin[i] + fin[j]) % 2 then ok = false end end end
        end
        if ok then out[r * 10 + c] = true end
    end end end
    return out
end
do
    local cen = E.newBoard("european"); cen[2][4] = 1; cen[4][4] = 2
    check(next(finals("european", cen)) == nil, "European with the centre empty can never end with one peg")
    local f = finals("european", E.newBoard("european"))
    check(f[64], "European start (2,4) allows the last peg at (6,4)")
    check(finals("english", E.newBoard("english"))[44], "English start allows the last peg in the centre")
end

-- replay a solution with canJump; moves are "rc-rc" (from - to)
local function replay(v, list)
    local g = E.newBoard(v)
    for mv in list:gmatch("%S+") do
        local r1, c1, r2, c2 = mv:match("(%d)(%d)%-(%d)(%d)")
        r1, c1, r2, c2 = tonumber(r1), tonumber(c1), tonumber(r2), tonumber(c2)
        local dr, dc = (r2 - r1) / 2, (c2 - c1) / 2
        if not E.canJump(v, g, r1, c1, dr, dc) then return nil, mv end
        g[r1][c1] = 2; g[r1 + dr][c1 + dc] = 2; g[r2][c2] = 1
    end
    return g
end
do
    local g, badmv = replay("english", "24-44 32-34 13-33 15-13 34-32 31-33 35-15 37-35 43-23 13-33 41-43 43-23 45-25 15-35 47-45 45-25 63-43 51-53 53-33 23-43 43-45 55-35 25-45 57-55 54-56 75-55 45-65 73-75 75-55 56-54 64-44")
    check(g and E.countPegs(g) == 1 and E.perfect("english", g), "English: a 31-move solution ends with one peg in the centre" .. (badmv and (" (refused " .. badmv .. ")") or ""))
    check(g and not E.anyMoves("english", g), "no moves after the last peg")
    local h, badmv2 = replay("european", "22-24 25-23 42-22 22-24 34-32 14-34 31-33 34-32 36-34 44-24 51-31 31-33 43-23 13-33 56-36 26-46 54-56 52-54 56-36 37-35 45-25 15-35 73-53 75-55 54-56 57-55 74-54 54-56 66-46 47-45 45-25 25-23 23-43 43-63 62-64")
    check(h and E.countPegs(h) == 1 and E.perfect("european", h), "European: a 35-move solution ends with one peg opposite the start" .. (badmv2 and (" (refused " .. badmv2 .. ")") or ""))
end

-- jumps: only over a peg, into an empty hole on the board
do
    local g = E.newBoard("english")
    check(E.canJump("english", g, 2, 4, 1, 0), "2,4 can jump down into the centre")
    check(not E.canJump("english", g, 3, 4, 1, 0), "3,4 cannot jump onto a peg")
    check(not E.canJump("english", g, 1, 3, 0, -1), "no jump off the board")
    check(E.canJump("english", g, 4, 2, 0, 1), "4,2 over 4,3 lands on 4,4: legal")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
