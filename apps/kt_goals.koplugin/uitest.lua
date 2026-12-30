-- Scripted UI test (ktmock): 15 goals go on pages of rows that keep their size; the last one can be
-- reached with Next and selected, and +1 updates it.
local ui = ...
local UIManager = require("ui/uimanager")
local DATA = (os.getenv("KT_MOCK_DATA") or "") .. "/goals/"
ui.check(table.concat(ui.labels(), "|"):find("New", 1, true) ~= nil, "New button")
os.execute("mkdir -p '" .. DATA .. "'")
local t = {}
for i = 1, 15 do t[i] = string.format('{ name = "Goal %d", target = 10, done = %d, unit = "km", due = "" }', i, i % 10) end
local f = assert(io.open(DATA .. "state.lua", "w"))
f:write("return { goals = { " .. table.concat(t, ", ") .. " } }\n")
f:close()
for i = #ui.shown, 1, -1 do UIManager:close(ui.shown[i]) end
_G.KT_APPS.goals(function() end)
local function saved() return dofile(DATA .. "state.lua").goals end
-- the pager strip is the bottom 100 px of the board (976 px): Next is on the right
local fy = (976 - 50) / 976
ui.tapBoard(0.15, fy) -- Prev on page 1 does nothing
ui.tapBoard(0.85, fy)
ui.tapBoard(0.85, fy)
ui.tapBoard(0.85, fy) -- past the last page: stays on page 3
ui.tapBoard(0.5, (2 * 146 + 73) / 976) -- third row of page 3 (13, 14, 15) = goal 15, the last
ui.press("^button %+1$")
local g = saved()
ui.check(g[15].done == 6, "goal 15 selected and +1 (done " .. tostring(g[15].done) .. ")")
ui.check(g[1].done == 1 and g[13].done == 3, "goals 1 and 13 untouched")
-- back one page: first row there is goal 7
ui.tapBoard(0.15, fy)
ui.tapBoard(0.5, 0.05)
ui.press("^button %+1$")
ui.check(saved()[7].done == 8, "goal 7 on page 2 (done " .. tostring(saved()[7].done) .. ")")
-- a tap on the empty fourth row of page 3 selects nothing new
ui.tapBoard(0.85, fy)
ui.tapBoard(0.5, 0.5)
ui.press("^button %+1$")
ui.check(saved()[7].done == 9 and saved()[15].done == 6, "empty slot keeps goal 7 selected")
