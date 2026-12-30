-- Scripted UI test (ktmock): play with the arrow buttons until the game is over, then Undo takes the
-- last move back once (the game goes on from the board before it), a second Undo does nothing, and
-- the game can be played on from there.
local ui = ...
local path = (os.getenv("KT_MOCK_DATA") or "/tmp/ktmock-g2048") .. "/g2048/state.lua"
local function state() local ok, t = pcall(dofile, path) return ok and type(t) == "table" and t or nil end
local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end
local ARROWS = { "←", "↑", "↓", "→" }
local function playToEnd()
    for k = 1, 5000 do
        local s = state()
        if s and s.over then return s, k end
        ui.press("^button " .. ARROWS[k % 4 + 1] .. "$")
    end
end
-- Undo during play: one step back
ui.press("^button →$"); ui.press("^button ↓$")
local s0 = state()
ui.press("^button Undo$")
local s1 = state()
ui.check(s1 and s0 and same(s1.grid, s0.prev_grid) and s1.prev_grid == nil, "Undo during play takes back the last move")

for round = 1, 2 do
    local s = playToEnd()
    ui.check(s ~= nil, "round " .. round .. ": a game played with the arrows ends")
    if not s then return end
    ui.check(type(s.prev_grid) == "table", "round " .. round .. ": the move that ended the game is kept for Undo")
    local prev, prevScore = s.prev_grid, s.prev_score
    ui.press("^button Undo$")
    local u = state()
    ui.check(u and not u.over and same(u.grid, prev) and u.score == prevScore and u.prev_grid == nil,
        "round " .. round .. ": Undo after game over gives back the board before the last move, and the game goes on")
    ui.press("^button Undo$")
    local u2 = state()
    ui.check(u2 and same(u2.grid, prev) and not u2.over, "round " .. round .. ": a second Undo changes nothing (one step only)")
    -- play on: some direction moves from the board before the last move
    local moved = false
    for _, a in ipairs(ARROWS) do
        ui.press("^button " .. a .. "$")
        local t = state()
        if t and not same(t.grid, prev) then moved = true break end
    end
    ui.check(moved, "round " .. round .. ": the game can be played on after the Undo")
end
