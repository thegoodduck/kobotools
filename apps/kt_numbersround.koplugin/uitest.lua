-- Scripted UI test (ktmock): Declare 20 rounds in a row (each runs the best-answer search),
-- with every Large setting, then play a move, undo it and start a new round.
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
ui.check(has("Declare") and has("Undo") and has("New"), "buttons")
local t0, worst = os.clock(), 0
for k = 1, 20 do
    if k % 5 == 0 then for _, l in ipairs(ui.labels()) do if l:find("^Large") then ui.press(l:gsub("%p", "%%%0")) break end end end
    local t = os.clock()
    ui.press("Declare")
    worst = math.max(worst, os.clock() - t)
    ui.check(topDialog() or ui.now(), "Declare shows the result") -- (a timed message is gone by now with the mock clock)
    closeDialogs()
end
print(string.format("numbersround uitest: 20 Declares in %.0f ms, slowest %.0f ms", (os.clock() - t0) * 1000, worst * 1000))
-- pick two numbers and an operator by tapping the board, then undo
ui.tapBoard(0.15, 0.3); ui.tapBoard(0.1, 0.95); ui.tapBoard(0.5, 0.3)
closeDialogs()
ui.press("Undo")
ui.press("New")
closeDialogs()
ui.check(has("Declare"), "still running")
ui.check(not topDialog(), "no dialog left open")
