-- Dice Climb: columns 2..12 of heights 3 5 7 9 11 13 11 9 7 5 3. Roll four dice, pair them into two sums and climb
-- those columns with up to three runner markers per turn. Stop to keep the progress; a roll with no usable sum busts.
-- Reaching the top claims the column for good; three columns win.
local E = {}
E.H = { [2] = 3, [3] = 5, [4] = 7, [5] = 9, [6] = 11, [7] = 13, [8] = 11, [9] = 9, [10] = 7, [11] = 5, [12] = 3 }
E.WEIGHT = { [2] = 6, [3] = 5, [4] = 4, [5] = 3, [6] = 2, [7] = 1, [8] = 2, [9] = 3, [10] = 4, [11] = 5, [12] = 6 }
function E.new(n)
    local G = { n = n, pos = {}, claimed = {}, wins = {}, turn = 1 }
    for p = 1, n do G.pos[p] = {}; G.wins[p] = 0; for s = 2, 12 do G.pos[p][s] = 0 end end
    E.startTurn(G)
    return G
end
function E.startTurn(G) G.run = {}; G.runners = 0; G.dice = nil end
local function height(G, s) return G.run[s] or G.pos[G.turn][s] end
E.height = height
-- can column s advance by k more steps given a runner budget (run: temp table, used: runner count)?
local function canUse(G, s, run, used)
    if G.claimed[s] then return false, used end
    local h = run[s] or G.pos[G.turn][s]
    if h >= E.H[s] then return false, used end
    if not run[s] then if used >= 3 then return false, used end used = used + 1 end
    return true, used
end
-- the moves a roll allows: list of { sums } (one or two sums), without duplicates
function E.options(G, dice)
    local d = dice
    local pairs3 = { { d[1] + d[2], d[3] + d[4] }, { d[1] + d[3], d[2] + d[4] }, { d[1] + d[4], d[2] + d[3] } }
    local out, seen = {}, {}
    local function add(list)
        local t = {}
        for i, v in ipairs(list) do t[i] = v end
        table.sort(t)
        local k = table.concat(t, "+")
        if not seen[k] then seen[k] = true; out[#out + 1] = t end
    end
    for _, pr in ipairs(pairs3) do
        local a, b = pr[1], pr[2]
        -- both together?
        local run = {}
        for s, v in pairs(G.run) do run[s] = v end
        local used = G.runners
        local okA, uA = canUse(G, a, run, used)
        local both = false
        if okA then
            run[a] = (run[a] or G.pos[G.turn][a]) + 1
            local okB = canUse(G, b, run, uA)
            if okB then both = true end
        end
        if both then add({ a, b })
        else
            local oa = canUse(G, a, G.run, G.runners)
            local ob = canUse(G, b, G.run, G.runners)
            if oa then add({ a }) end
            if ob and b ~= a then add({ b }) end
        end
    end
    return out
end
function E.apply(G, mv)
    for _, s in ipairs(mv) do
        if not G.run[s] then G.run[s] = G.pos[G.turn][s]; G.runners = G.runners + 1 end
        G.run[s] = math.min(E.H[s], G.run[s] + 1)
    end
end
-- keep the run: move the player's markers up; claim finished columns; returns true when the player won
function E.stop(G)
    local p = G.turn
    for s, h in pairs(G.run) do
        G.pos[p][s] = h
        if h >= E.H[s] and not G.claimed[s] then
            G.claimed[s] = p
            G.wins[p] = G.wins[p] + 1
            for q = 1, G.n do if q ~= p then G.pos[q][s] = 0 end end
        end
    end
    E.startTurn(G)
    return G.wins[p] >= 3
end
function E.nextPlayer(G)
    G.turn = G.turn % G.n + 1
    E.startTurn(G)
end
function E.roll() return { math.random(6), math.random(6), math.random(6), math.random(6) } end

-- ---------------------------------------------------------------- computer
-- pick a move: progress relative to column length, prefer existing runners, finishing a column
function E.chooseMove(G, opts)
    local best, bv
    for _, mv in ipairs(opts) do
        local v = 0
        local run = {}
        for s, h in pairs(G.run) do run[s] = h end
        local used = G.runners
        for _, s in ipairs(mv) do
            if not run[s] then run[s] = G.pos[G.turn][s]; used = used + 1; v = v - 2 end
            run[s] = math.min(E.H[s], run[s] + 1)
            v = v + 10 / E.H[s] + (7 - math.abs(7 - s)) * 0.4
            if run[s] >= E.H[s] then v = v + 8 end
        end
        if used >= 3 then v = v - 1 end
        if not bv or v > bv then best, bv = mv, v end
    end
    return best
end
-- keep rolling? a progress score in the style of the "rule of 28"
function E.shouldStop(G, boldness)
    local score = 0
    for s, h in pairs(G.run) do
        local gained = h - G.pos[G.turn][s]
        score = score + gained * E.WEIGHT[s] + 2 * E.WEIGHT[s]
        if h >= E.H[s] then return true end -- just claimed a column: bank it
    end
    if G.runners < 3 then return false end
    return score >= (boldness or 28)
end
return E
