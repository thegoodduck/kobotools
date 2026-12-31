-- Scripted UI test (ktmock): rules and records, undo and hint, then play a whole game by tapping
-- squares until the end panel, start the next game from it, change the level and give up a game.
local ui = ...
-- the dialog a user sees on top (a toast takes no taps), and closing it the way they would:
-- tap an InfoMessage, Close a viewer, Cancel a confirm box or a choice list
local DLG = { InfoMessage = "^infomessage", TextViewer = "^button Close$", ConfirmBox = "^button Cancel$", ButtonDialog = "^button Cancel$" }
local function topDialog()
    for i = #ui.shown, 1, -1 do
        local w = ui.shown[i]
        if type(w) == "table" and not w.toast then return DLG[w.__name] and w or nil end
    end
end
local function closeDialogs()
    for _ = 1, 8 do
        local w = topDialog()
        if not w then return end
        ui.press(DLG[w.__name])
    end
end
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
local function saved(file)
    local f = io.open((os.getenv("KT_MOCK_DATA") or "") .. "/lumen/" .. file)
    local t = f and f:read("*a") or ""
    if f then f:close() end
    return t
end
-- the centre of square (c, r) as a fraction of the board widget (1012 x 1098 at 1072 x 1448)
local function sq(c, r) ui.tapBoard((56 + (c - 0.5) * 132) / 1012, (154 + (r - 0.5) * 132) / 1098) end
-- the saved game in progress (nil when none is kept)
local M = dofile("apps/kt_lumen.koplugin/ktlumen.lua")
local function game()
    local ok, t = pcall(dofile, (os.getenv("KT_MOCK_DATA") or "") .. "/lumen/game.lua")
    return ok and type(t) == "table" and t.game and M.restore(t.game.s) or nil
end
local function games()
    local t, n = saved("state.lua"), 0
    for k in t:gmatch('%["[wld]"%] = (%d+)') do n = n + tonumber(k) end
    return n
end

ui.check(has("Undo") and has("Hint") and has("New") and has("Level") and has("Records") and has("Rules"), "buttons")
ui.press("Rules")
ui.check(topDialog(), "rules open in a viewer")
closeDialogs()
ui.press("Records")
ui.check(topDialog(), "records open in a viewer")
closeDialogs()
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
ui.timers(3) -- if the computer goes first, let it move
local g = game()
ui.check(g and not g.over and g.turn == 1 and g.ply <= 1, "the panel starts the next game, your move")
-- before your first move a level change costs nothing: no question, no loss
ui.press("Level")
ui.press("^button Easy")
ui.check(not topDialog(), "no give-up question before your first move")
ui.timers(3)
ui.check(games() == 1 and saved("state.lua"):find('%["level"%] = 1') ~= nil, "level change before your first move: no loss, level kept")
-- play one legal move by tapping its square (which squares are open depends on the rocks and the computer's lamp)
g = game()
local ply = g and g.ply or -1
local open = g and M.legal(g, 1) or {}
ui.check(#open > 0, "a square to play")
if open[1] then sq(M.xy(open[1])) end
ui.timers(3)
g = game()
ui.check(g and g.ply >= ply + 1, "the tapped square was played")
ui.check(saved("game.lua"):find('%["s"%]') ~= nil, "a game in progress is kept")
-- now a level change gives up the game in progress (a loss), after asking
ui.press("Level")
ui.press("^button Hard")
ui.check(topDialog() and topDialog().__name == "ConfirmBox", "asks before giving up a game you played in")
ui.press("^button New game$")
ui.timers(3)
ui.check(games() == 2 and saved("state.lua"):find('%["level"%] = 3') ~= nil, "level change gives up the game and keeps the level")
do
    local ok, st = pcall(dofile, (os.getenv("KT_MOCK_DATA") or "") .. "/lumen/state.lua")
    local r = ok and type(st) == "table" and type(st.record) == "table" and st.record[1]
    ui.check(r and r.l == 1 and r.w == 0 and r.d == 0, "the given-up game is a loss at Easy, the level it was played at")
end
for r = 1, 7 do sq(r, r) ui.timers(2) end
closeDialogs()
ui.press("New")
closeDialogs()
ui.press("Records")
ui.check(topDialog(), "records open in a viewer")
closeDialogs()
ui.check(not topDialog(), "no dialog left open")
