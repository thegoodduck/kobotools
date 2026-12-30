-- Chomp rules: each bar size, a bite takes the whole rectangle down and right, the poisoned square is
-- never offered, the player left with only the poison loses; an independent solver confirms every
-- bar is a first-player win (the strategy-stealing proof), and the computer on Hard always picks a
-- winning bite when there is one (square bars: (2,2); two rows: the corner square).
-- Run: luajit apps/kt_chomp.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
-- open the app with stand-ins for ktkit and the duel engine's screen, and keep the game table it hands to D.run
local function duel(app, optOver)
    local D = dofile("apps/kt_kit.koplugin/ktduel.lua")
    local g
    local any
    any = setmetatable({}, { __index = function() return any end, __call = function() return any end })
    local function settings()
        return { readSetting = function(_, _, d) return d end, saveSetting = function() end, delSetting = function() end, flush = function() end }
    end
    local K = setmetatable({ settings = settings, seed = function() end }, { __index = function() return any end })
    local oldK, oldD = package.loaded.ktkit, package.loaded.ktduel
    package.loaded.ktkit = K
    package.loaded.ktduel = setmetatable({ run = function(t) g = t end }, { __index = D })
    assert(loadfile("apps/kt_" .. app .. ".koplugin/app.lua"))()(function() end)
    package.loaded.ktkit, package.loaded.ktduel = oldK, oldD
    local opt = {}
    for _, o in ipairs(g.options or {}) do opt[o.key] = o.values[o.default or 1] end
    for k, v in pairs(optOver or {}) do opt[k] = v end
    return g, D, opt
end
local g, D, opt = duel("chomp")
local function S(len, turn) local R = #len return { len = len, turn = turn or 1, R = R, C = len[1] } end
-- an independent solver: true when the player to move wins
local memo = {}
local function bite(len, r, c)
    local o = {}
    for i = 1, #len do o[i] = (i >= r and len[i] >= c) and c - 1 or len[i] end
    return o
end
local function win(len)
    local k = table.concat(len, ",")
    if memo[k] ~= nil then return memo[k] end
    local v = false
    for r = 1, #len do
        for c = 1, len[r] do
            if not (r == 1 and c == 1) and not win(bite(len, r, c)) then v = true break end
        end
        if v then break end
    end
    memo[k] = v
    return v
end

for _, sz in ipairs({ 46, 57, 68, 710 }) do
    local s = g.new({ size = sz }, {})
    local R, C = s.R, s.C
    local full = true
    for r = 1, R do if s.len[r] ~= C then full = false end end
    check(full and #g.moves(s) == R * C - 1, R .. "x" .. C .. " bar: " .. (R * C - 1) .. " bites, not the poison")
    check(win(s.len), R .. "x" .. C .. ": the first player can win")
    local m = g.ai(s, 3)
    check(not win(bite(s.len, m[1], m[2])), R .. "x" .. C .. ": the computer on Hard opens with a winning bite")
end
-- a bite takes everything below and to the right
do
    local s = S({ 5, 5, 5, 5 })
    local nx = g.play(s, { 2, 3 })
    check(table.concat(nx.len, ",") == "5,2,2,2" and nx.turn == 2, "biting (2,3) leaves rows of 5, 2, 2, 2")
    local nz = g.play(nx, { 1, 4 })
    check(table.concat(nz.len, ",") == "3,2,2,2", "biting (1,4) cuts the top row back to 3")
    local col = g.play(nz, { 3, 1 })
    check(table.concat(col.len, ",") == "3,2,0,0", "biting (3,1) takes the bottom two rows")
end
-- the end: only the poison left, no bite, the player to move loses
do
    local s = S({ 1, 0, 0, 0 }, 2)
    check(#g.moves(s) == 0 and g.over(s) == nil, "only the poison left: no bite (the duel engine then counts it as a loss)")
end
-- known winning bites
do
    for k = 2, 6 do
        local len = {}
        for r = 1, k do len[r] = k end
        check(not win(bite(len, 2, 2)), k .. "x" .. k .. ": biting (2,2) wins")
    end
    for c = 2, 9 do check(not win(bite({ c, c }, 2, c)), "2x" .. c .. ": biting the bottom-right square wins") end
end
-- the computer on Hard finds a winning bite in every winning position of random games
do
    math.randomseed(59)
    local okAI, legal, tried = true, true, 0
    for gi = 1, 60 do
        local s = g.new({ size = ({ 46, 57, 68, 710 })[gi % 4 + 1] }, {})
        while #g.moves(s) > 0 do
            local ms = g.moves(s)
            local m
            if gi % 2 == 0 then
                m = g.ai(s, 3)
                tried = tried + 1
                if win(s.len) and win(bite(s.len, m[1], m[2])) then okAI = false end
            else m = g.ai(s, (gi % 3) + 1) end
            local found = false
            for _, x in ipairs(ms) do if x[1] == m[1] and x[2] == m[2] then found = true end end
            if not found then legal = false end
            s = g.play(s, m)
        end
    end
    check(okAI, "Hard never misses a winning bite (" .. tried .. " positions)")
    check(legal, "every computer bite is legal at every level")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
