-- Scripted UI test (ktmock): play many turns through the app's own taps. After each roll the
-- script reads the saved game, asks the rules engine for a legal move and taps it on the board,
-- so hits, bar entries, the forced-move rules and the computer's replies all run in the app.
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
local E = dofile("tools/lib/engine.lua")("apps/kt_backgammon.koplugin/app.lua", { "legalMoves" })
local path = (os.getenv("KT_MOCK_DATA") or "/tmp/ktmock-backgammon") .. "/backgammon/state.lua"
local function state() local ok, t = pcall(dofile, path) return ok and t and t.game end
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
-- board point / bar / tray -> fraction of the board widget (13 point columns of ~7.2% plus the tray)
local PW = 0.0723
local function tapAt(b)
    if b == 0 then ui.tapBoard(0.97, 0.5) return end          -- bear off
    if b == 25 then ui.tapBoard(6.5 * PW, 0.6) return end     -- bar
    local col, top
    if b <= 12 then col, top = 12 - b, false else col, top = b - 13, true end
    local x = col + (col >= 6 and 1 or 0) + 0.5
    ui.tapBoard(x * PW, top and 0.2 or 0.6)
end
local moved, turns, wrong = 0, 0, 0
for _ = 1, 60 do
    closeDialogs()
    local g = state()
    if g and g.turn == -1 then ui.timers(4) g = state() end
    -- no saved game yet (a new game is saved at its first roll), or white to roll
    if not g or (g.turn == 1 and #(g.dice or {}) == 0) then ui.press("Roll") g = state() end
    if not g or g.turn ~= 1 then
        ui.timers(4)
    else
        turns = turns + 1
        for _ = 1, 4 do
            g = state()
            if not g or g.turn ~= 1 or #g.dice == 0 then break end
            local P = { pts = g.pts, bar = g.bar, off = g.off }
            local ms = E.legalMoves(P, 1, g.dice)
            if #ms == 0 then break end
            local m = ms[math.random(#ms)]
            local before = #g.dice
            tapAt(m[1] == 25 and 25 or m[1])
            tapAt(m[2])
            closeDialogs() -- a won game's message
            local g2 = state()
            if not g2 or #g2.dice < before or g2.turn ~= 1 then moved = moved + 1
            else
                wrong = wrong + 1
                print("missed", m[1], m[2], m[3], "dice", table.concat(g.dice, ","), "pts", table.concat(g.pts, " "), "bar", g.bar[1], g.bar[2])
            end
        end
        ui.timers(4)
    end
end
closeDialogs()
ui.check(not topDialog(), "no dialog left open")
ui.check(turns >= 20, "played at least 20 turns (" .. turns .. ")")
ui.check(moved >= 40, "made at least 40 moves by tapping (" .. moved .. ")")
ui.check(wrong == 0, "every legal move tapped was taken (" .. wrong .. " missed)")
