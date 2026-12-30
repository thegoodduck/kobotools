-- Mū tōrere rules: eight rim points and the centre, the centre only from beside an enemy piece, out
-- of the centre anywhere, blocked player loses; a full solve shows nobody can force a win (the known
-- result: a draw with best play); AI and random games.
-- Run: luajit apps/kt_mutorere.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_mutorere.koplugin/app.lua", { "D", "moves", "play", "over", "eval", "newState" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function st(str, turn) -- 9 chars: centre then points 1..8, "." empty, "B" 1, "W" 2
    local b = {}
    for i = 0, 8 do local ch = str:sub(i + 1, i + 1) b[i] = ch == "B" and 1 or (ch == "W" and 2 or 0) end
    return { b = b, turn = turn or 1, ply = 0 }
end
do
    local s = E.newState()
    local ms = E.moves(s)
    local froms = {}
    for _, m in ipairs(ms) do froms[m[1]] = m[2] end
    check(#ms == 2 and froms[1] == 0 and froms[4] == 0, "opening: only the two end pieces (next to White) may enter the centre")
    -- a piece with no enemy neighbour can't go to the centre
    local s2 = st(".BBBBWWWW", 1)
    for _, m in ipairs(E.moves(s2)) do check(m[1] == 1 or m[1] == 4, "inner pieces can't enter the centre") end
    -- out of the centre to the one empty point
    local s3 = st("B.BBBWWWW", 1)
    local out = false
    for _, m in ipairs(E.moves(s3)) do if m[1] == 0 and m[2] == 1 then out = true end end
    check(out, "the centre piece can move out to the empty point")
    -- rim step to a neighbouring empty point
    local s4 = st("WBB.BWWBW", 1)
    local rim = 0
    for _, m in ipairs(E.moves(s4)) do if m[2] == 3 then rim = rim + 1 end end
    check(rim == 2, "both rim neighbours of the empty point can step in")
    -- blocked: the empty point sits between two White pieces and White holds the centre
    local blocked = st("W.WBBBBWW", 1)
    check(#E.moves(blocked) == 0 and E.over(blocked) == 2, "Black can't move: White wins")
    -- the same with White to move is not over
    blocked.turn = 2
    check(E.over(blocked) == nil and #E.moves(blocked) == 3, "White to move there has two steps and the centre piece out")
end
-- game value by retrograde analysis over all positions (who can force a block, ignoring the move cap)
do
    local states, list = {}, {}
    local function key(s) local t = { s.turn } for i = 0, 8 do t[#t + 1] = s.b[i] end return table.concat(t) end
    local function add(s) local k = key(s) if not states[k] then states[k] = { s = s, val = nil }; list[#list + 1] = k end return k end
    add(E.newState())
    local i = 1
    while i <= #list do
        local s = states[list[i]].s
        states[list[i]].kids = {}
        for _, m in ipairs(E.moves(s)) do local t = E.play(s, m) t.ply = 0 states[list[i]].kids[#states[list[i]].kids + 1] = add(t) end
        i = i + 1
    end
    for _, k in ipairs(list) do local e = states[k] if #e.kids == 0 then e.val = 3 - e.s.turn end end
    local changed = true
    while changed do
        changed = false
        for _, k in ipairs(list) do
            local e = states[k]
            if not e.val then
                local p, allLose = e.s.turn, true
                for _, c in ipairs(e.kids) do
                    local v = states[c].val
                    if v == p then e.val = p; changed = true; break end
                    if v ~= 3 - p then allLose = false end
                end
                if not e.val and allLose then e.val = 3 - p; changed = true end
            end
        end
    end
    local wins = 0
    for _, k in ipairs(list) do if states[k].val then wins = wins + 1 end end
    check(states[key(E.newState())].val == nil, string.format("from the start nobody can force a win (%d positions, %d decided)", #list, wins))
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] end
math.randomseed(18)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, ended = true, 0
for gi = 1, 100 do
    local s = E.newState()
    for _ = 1, 100 do
        if E.over(s) then ended = ended + 1 break end
        local ms = E.moves(s)
        local m
        if gi <= 10 then m = E.D.alphabeta(g, s, { time = 0.02, depth = 8 }) else m = ms[math.random(#ms)] end
        local f = false
        for _, x in ipairs(ms) do if same(x, m) then f = true end end
        if not f then ok = false end
        s = E.play(s, m)
        local c = { [0] = 0, 0, 0 }
        for k = 0, 8 do c[s.b[k]] = c[s.b[k]] + 1 end
        if c[0] ~= 1 or c[1] ~= 4 or c[2] ~= 4 then ok = false end
    end
end
check(ok and ended == 100, "100 games (10 AI vs AI): legal moves only, one empty spot always, all end")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
