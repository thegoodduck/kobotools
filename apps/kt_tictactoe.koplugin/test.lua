-- Tic-Tac-Toe rules: the 8 lines, and the "unbeatable" claim checked exhaustively: against
-- every possible sequence of replies the AI never loses, moving first or second.
-- Run: luajit apps/kt_tictactoe.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_tictactoe.koplugin/app.lua", { "LINES3", "winner", "full", "aiMove" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
check(#E.LINES3 == 8, "8 lines")
for _, l in ipairs(E.LINES3) do
    local b = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    for _, i in ipairs(l) do b[i] = 2 end
    check(E.winner(b) == 2, "line " .. table.concat(l, "-") .. " wins")
end
check(E.winner({ 1, 1, 2, 2, 2, 1, 1, 2, 1 }) == nil and E.full({ 1, 1, 2, 2, 2, 1, 1, 2, 1 }), "a full board with no line is a draw")
-- every human line of play against the AI (the AI's random tie-breaks are all tried too,
-- by checking each move it may choose)
local losses, games = 0, 0
local function allBest(b, me)
    -- every move the AI may return: call it many times with different seeds
    local set = {}
    for s = 1, 12 do math.randomseed(s) set[E.aiMove(b, me)] = true end
    local t = {}
    for k in pairs(set) do t[#t + 1] = k end
    return t
end
local function play(b, toMove, ai)
    local w = E.winner(b)
    if w then games = games + 1; if w ~= ai then losses = losses + 1 end return end
    if E.full(b) then games = games + 1 return end
    if toMove == ai then
        for _, m in ipairs(allBest(b, ai)) do
            if b[m] ~= 0 then losses = losses + 1000 return end
            b[m] = ai; play(b, 3 - toMove, ai); b[m] = 0
        end
    else
        for i = 1, 9 do
            if b[i] == 0 then b[i] = toMove; play(b, 3 - toMove, ai); b[i] = 0 end
        end
    end
end
play({ 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 1, 1) -- AI moves first
play({ 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 1, 2) -- AI moves second
check(losses == 0, string.format("the AI never loses: %d complete games against every reply, %d lost", games, losses))
-- the AI takes an immediate win over a block
do
    local b = { 2, 2, 0, 1, 1, 0, 0, 0, 0 }
    check(E.aiMove(b, 2) == 3, "AI completes its own line before blocking")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
