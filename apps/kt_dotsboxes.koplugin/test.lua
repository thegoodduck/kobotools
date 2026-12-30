-- Dots and Boxes rules: 60 lines and 25 boxes wired correctly, completing a box (or two) with
-- one line, draw/undraw, the endgame solver against plain search, and AI games at every level.
-- Run: luajit apps/kt_dotsboxes.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_dotsboxes.koplugin/app.lua",
    { "NB", "NLINES", "NBOX", "hId", "vId", "bId", "LINE_BOXES", "BOX_LINES", "newState", "draw", "undraw",
      "capturable", "safeLines", "solveExact", "aiChoose" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
check(E.NB == 5 and E.NLINES == 60 and E.NBOX == 25, "5x5 boxes, 60 lines")
local one, two = 0, 0
for l = 1, E.NLINES do
    local k = #E.LINE_BOXES[l]
    if k == 1 then one = one + 1 elseif k == 2 then two = two + 1 end
end
check(one == 20 and two == 40, "20 border lines touch one box, 40 inner lines touch two")
local distinct = true
for b = 1, E.NBOX do
    local s = {}
    for _, l in ipairs(E.BOX_LINES[b]) do if s[l] then distinct = false end s[l] = true end
end
check(distinct, "each box has 4 different lines")
-- box (2,2) is closed by H(2,2), H(3,2), V(2,2), V(2,3)
do
    local S = E.newState()
    E.draw(S, E.hId(2, 2), 1); E.draw(S, E.hId(3, 2), 2); E.draw(S, E.vId(2, 2), 1)
    check(#E.capturable(S) == 1 and E.capturable(S)[1] == E.vId(2, 3), "the fourth side is capturable")
    local done = E.draw(S, E.vId(2, 3), 2)
    check(done == 1 and S.owner[E.bId(2, 2)] == 2 and S.left == 24, "the player drawing the fourth side owns the box")
    E.undraw(S, E.vId(2, 3))
    check(S.owner[E.bId(2, 2)] == 0 and S.left == 25 and S.sides[E.bId(2, 2)] == 3, "undraw restores it")
    -- one line closing two boxes at once
    local T = E.newState()
    for _, l in ipairs({ E.hId(1, 1), E.hId(2, 1), E.vId(1, 1), E.hId(1, 2), E.hId(2, 2), E.vId(1, 3) }) do E.draw(T, l, 1) end
    check(E.draw(T, E.vId(1, 2), 2) == 2, "the line between two three-sided boxes closes both")
end
-- solver vs plain search on random endgames with few lines left
do
    math.randomseed(6)
    local function plain(S)
        if S.left == 0 then return 0 end
        local best = -99
        for l = 1, E.NLINES do
            if S.drawn[l] == 0 then
                local done = E.draw(S, l, 1)
                local v = done > 0 and (done + plain(S)) or -plain(S)
                E.undraw(S, l)
                if v > best then best = v end
            end
        end
        return best
    end
    local okAll = true
    for _ = 1, 25 do
        local S = E.newState()
        local order = {}
        for l = 1, E.NLINES do order[l] = l end
        for i = #order, 2, -1 do local j = math.random(i) order[i], order[j] = order[j], order[i] end
        for i = 1, E.NLINES - 8 do E.draw(S, order[i], (i % 2) + 1) end
        local vals = E.solveExact(S, 30)
        if not vals then okAll = false break end
        for l, v in pairs(vals) do
            local done = E.draw(S, l, 1)
            local want = done > 0 and (done + plain(S)) or -plain(S)
            E.undraw(S, l)
            if v ~= want then okAll = false end
        end
    end
    check(okAll, "the endgame solver matches plain search on 25 random 8-line endgames")
end
-- whole games: AI levels against each other, all 25 boxes owned, the mover keeps the turn after a box
do
    math.randomseed(9)
    local okAll, games = true, 60
    for g = 1, games do
        local S, who, caps = E.newState(), 1, 0
        local lv = { (g % 3) + 1, ((g + 1) % 3) + 1 }
        while S.left > 0 do
            local l = E.aiChoose(S, lv[who], caps, 0.05)
            if not l or S.drawn[l] ~= 0 then okAll = false break end
            local done = E.draw(S, l, who)
            if done == 0 then who = 3 - who; caps = 0 else caps = caps + done end
        end
        local a, b = 0, 0
        for k = 1, E.NBOX do if S.owner[k] == 1 then a = a + 1 elseif S.owner[k] == 2 then b = b + 1 end end
        if a + b ~= 25 then okAll = false end
    end
    check(okAll, games .. " AI games (Easy/Normal/Hard mixed): legal lines, all 25 boxes owned")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
