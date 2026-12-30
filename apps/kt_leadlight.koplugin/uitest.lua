-- Scripted UI test (ktmock): how to play and records, picking dice and tints, a tap off the line, undo,
-- then a whole window played by tapping (Hint picks the dice, the test taps the square) to the end panel,
-- the next window from the panel, and a new random window from New.
local ui = ...
local M = require("ktleadlight")
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
local function file(name)
    local f = io.open((os.getenv("KT_MOCK_DATA") or "") .. "/leadlight/" .. name)
    local t = f and f:read("*a") or ""
    if f then f:close() end
    return t
end
local function saved()
    local fn = loadstring(file("game.lua"))
    local ok, t = pcall(fn or error)
    return ok and type(t) == "table" and type(t.game) == "table" and M.restore(t.game.s) or nil
end
local function played() return tonumber(file("state.lua"):match('%["played"%] = (%d+)') or "0") end
-- board 1012 x 976 at 1072 x 1448: squares of 126 from (191, 134); dice of 136 at x 151 + 287 (k - 1), y 788
local function sq(c) local x, y = M.xy(c) ui.tapBoard((191 + (x - 0.5) * 126) / 1012, (134 + (y - 0.5) * 126) / 976) end
local function die(k) ui.tapBoard((151 + (k - 1) * 287 + 68) / 1012, (788 + 68) / 976) end

ui.check(has("Tint −") and has("Tint +") and has("Hint") and has("Undo") and has("New") and has("Records") and has("How to play"), "buttons")
ui.press("How to play")
ui.press("Records")
ui.press("Undo") -- nothing to undo yet: must not break
ui.press("Tint +") -- no die picked yet: must not break
local s0 = saved()
ui.check(s0 and s0.daily ~= nil and s0.round == 1, "the first window is today's")

-- a square before a die, a die, a tint up and down, a square off the line, the die off again
sq(13)
die(1)
ui.press("Tint +")
ui.press("Tint −")
ui.press("Tint −")
local set = M.lineCells(s0.g, s0.dice[2])
for c in pairs(M.lineCells(s0.g, s0.dice[3])) do set[c] = true end
local off
for c = 1, M.SIZE do if not set[c] then off = c break end end
if off then sq(off) end
ui.check(saved().round == 1, "a square off both lines takes no glass")
die(1)
die(2) -- colour
die(3) -- line
die(3) -- line off again
die(2) -- colour off

-- one real move by hand: colour die 1, line die 2, the first square of its line
local s = saved()
die(1)
die(2)
local first
for c = 1, M.SIZE do if M.lineCells(s.g, s.dice[2])[c] then first = c break end end
sq(first)
local s1 = saved()
ui.check(s1 and s1.round == 2 and s1.g[first] == s.dice[1], "a move by hand sets the colour die's glass")
ui.press("Undo")
ui.check(saved().round == 1, "undo takes it back")
ui.press("Undo")

-- play the window out with Hint
local guard = 0
while played() == 0 and guard < 40 do
    guard = guard + 1
    ui.press("Hint")
    local now = saved()
    if not now then break end
    local m = M.choose(now)
    sq(m.c)
end
ui.check(played() == 1, "a whole window played and recorded")
ui.check(not file("game.lua"):find('%["s"%]'), "a finished window is not kept to resume")
-- a tap beside the panel shows the window; again shows the panel; then the panel starts the next window
sq(1)
sq(1)
ui.tapBoard((191 + 315) / 1012, (134 + 315) / 976)
local n = saved()
ui.check(n and n.round == 1 and not n.over, "the panel starts a new window")
die(1) die(2)
local c2
for c = 1, M.SIZE do if M.lineCells(n.g, n.dice[2])[c] then c2 = c break end end
sq(c2)
ui.check(saved().round == 2, "a move in the new window is kept")
ui.press("New")
ui.press("A new random window")
if has("New window") then ui.press("New window") end
local r = saved()
ui.check(r and r.round == 1 and r.daily == nil, "New: a fresh random window")
ui.press("Records")

-- a soak of random taps on dice, squares and buttons (ktmock's own random taps seldom reach the
-- board here): the saved window must stay sound, moves must get made and windows finished
local rr = M.rng(tonumber(os.getenv("KT_MOCK_SEED") or "") or 777)
local before, moves, sound = played(), 0, true
local last = saved() and saved().round or 1
local btn = { "Tint −", "Tint +", "Hint", "Undo" }
for i = 1, 1000 do
    local k = rr.int(8)
    if k < 4 then sq(1 + rr.int(M.SIZE))
    elseif k < 7 then die(1 + rr.int(3))
    else ui.press(btn[1 + rr.int(#btn)]) end
    if i % 10 == 0 then
        local t = file("game.lua")
        local cur = saved()
        if t:find('%["s"%]') and not cur then sound = false end
        if cur and cur.round > last then moves = moves + 1 end
        last = cur and cur.round or 1
        if not cur then sq(13) end -- the end panel: start the next window
    end
end
ui.check(sound, "the kept window always restores")
ui.check(moves > 20, "random taps make moves (" .. moves .. ")")
ui.check(played() > before, "random taps finish windows (" .. (played() - before) .. ")")
