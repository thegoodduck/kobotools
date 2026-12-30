-- Scripted UI test (ktmock): rules and records, undo and hint, then play a whole game by tapping
-- squares until the end panel, start the next game from it, change the level and give up a game.
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
local function saved(file)
    local f = io.open((os.getenv("KT_MOCK_DATA") or "") .. "/lumen/" .. file)
    local t = f and f:read("*a") or ""
    if f then f:close() end
    return t
end
-- the centre of square (c, r) as a fraction of the board widget (1012 x 1098 at 1072 x 1448)
local function sq(c, r) ui.tapBoard((56 + (c - 0.5) * 132) / 1012, (154 + (r - 0.5) * 132) / 1098) end
local function games()
    local t, n = saved("state.lua"), 0
    for k in t:gmatch('%["[wld]"%] = (%d+)') do n = n + tonumber(k) end
    return n
end

ui.check(has("Undo") and has("Hint") and has("New") and has("Level") and has("Records") and has("Rules"), "buttons")
ui.press("Rules")
ui.press("Records")
ui.press("Undo") -- nothing to undo yet: must not break
ui.press("Hint")
ui.timers(3) -- if the computer goes first, let it move
-- two lamps, then take them back
sq(4, 4)
sq(4, 3)
sq(3, 4)
ui.press("Undo")
ui.press("Undo")
ui.press("Undo")
-- play the game out: tap every square in turn until the record shows a finished game
local rounds = 0
while games() == 0 and rounds < 12 do
    rounds = rounds + 1
    ui.press("Hint")
    for r = 1, 7 do for c = 1, 7 do if games() == 0 then sq(c, r) ui.timers(2) end end end
end
ui.check(games() == 1, "a whole game played and recorded (" .. games() .. ")")
ui.check(not saved("game.lua"):find('%["s"%]'), "a finished game is not kept to resume")
-- a tap beside the end panel hides it, the next shows it again; then tap the panel for the next game
sq(1, 1)
sq(1, 1)
ui.tapBoard(0.5, 0.5)
ui.timers(3)
sq(4, 4)
ui.timers(3)
sq(1, 1)
ui.timers(3)
ui.check(saved("game.lua"):find('%["s"%]') ~= nil, "a game in progress is kept")
-- change the level: gives up the game in progress (a loss)
ui.press("Level")
ui.press("Hard")
if has("New game") then ui.press("New game") end
ui.timers(3)
ui.check(games() == 2 and saved("state.lua"):find('%["level"%] = 3') ~= nil, "level change gives up the game and keeps the level")
for r = 1, 7 do sq(r, r) ui.timers(2) end
ui.press("New")
if has("Cancel") then ui.press("Cancel") end
ui.press("Records")
