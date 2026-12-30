-- ktmock's self-test script (run by tools/ktmock/selftest.sh, with and without KT_MOCK_CLOCK).
local ui = ...
local S = _G.KT_MOCKTEST
local clock = ui.now() ~= nil
-- 1. tapBoard reaches the tap board, not the bigger full-screen swipe catcher around it
ui.tapBoard(0.5, 0.25)
ui.check(#S.taps == 1, "tapBoard reached the board inside the swipe catcher")
ui.check(S.taps[1] and S.taps[1][1] == 400 and S.taps[1][2] == 150, "tap at the board's own fraction: " .. tostring(S.taps[1] and S.taps[1][1]) .. "," .. tostring(S.taps[1] and S.taps[1][2]))
ui.tapBoard(0.5, 0.5, "swipe")
ui.check(S.swipes == 1, "a swipe goes to the widget that takes swipes")
ui.tapBoard(0.5, 0.5, "hold")
ui.expectError("no board widget handles a 'hold'", "a gesture nothing handles is an error")
-- 2. a tap at a screen point goes through the widget tree: on the board, on a button, on nothing
ui.check(ui.tap(125 + 10, 10), "ui.tap on the board is handled")
ui.check(#S.taps == 2 and S.taps[2][1] == 10 and S.taps[2][2] == 10, "ui.tap reached the board at its local point")
ui.check(not ui.tap(5, 1000), "ui.tap on empty space is not handled")
ui.check(ui.tap(5, 300, "swipe"), "a swipe beside the board reaches the swipe catcher")
-- 3. timers left after a press are kept: the computer's five moves all happen
ui.press("^button AI$")
if clock then
    ui.check(S.moves == 5, "in the minute after the press the computer made all five moves: " .. S.moves)
else
    ui.check(S.moves >= 1 and S.moves < 5, "two rounds after the press the computer is still moving: " .. S.moves)
end
ui.timers(10)
ui.check(S.moves == 5, "the computer made all five moves (timers are kept between calls): " .. S.moves)
-- 4. a ConfirmBox closes itself after OK; an InfoMessage closes on its timeout, or on a tap
ui.press("^button Ask$")
ui.check(#ui.shown == 2, "the ConfirmBox is up")
ui.press("^button OK$")
ui.check(S.confirmed == 1 and #ui.shown == 1, "OK ran ok_callback and closed the ConfirmBox")
ui.press("^button Info$")
ui.check(#ui.shown == 2, "the InfoMessage is up")
ui.tap(125 + 10, 10)
ui.check(#ui.shown == 1 and S.dismissed == 1 and #S.taps == 2, "a tap closed the InfoMessage (dismiss_callback ran) and did not reach the board below")
ui.press("^button Note$")
if clock then
    ui.check(#ui.shown == 1, "the 3 s InfoMessage closed in the 60 s after the press")
else
    ui.check(#ui.shown == 2, "without the clock a timed InfoMessage stays until tapped")
    ui.press("infomessage")
    ui.check(#ui.shown == 1, "a tap closed it")
end
-- 5. the clock: real time without KT_MOCK_CLOCK; with it, taps and timers move it on
local t0 = os.time()
ui.press("^button Clock$")
if clock then
    ui.check(os.time() - t0 == 60, "a press let KT_MOCK_CLOCK=60 seconds pass: " .. (os.time() - t0))
    ui.check(#S.ticks == 2 and S.ticks[2] - S.ticks[1] == 60, "the 60 s clock timer ran once in that minute, at its due time")
    local n0 = #S.ticks
    ui.advance(600)
    ui.check(#S.ticks - n0 == 10, "ten minutes of a 60 s clock timer: " .. (#S.ticks - n0) .. " ticks")
    ui.check(S.ticks[#S.ticks] - S.ticks[#S.ticks - 1] == 60, "each tick saw the clock 60 s on")
    ui.check(os.date("%Y-%m-%d %H:%M", S.ticks[#S.ticks]) == os.date("%Y-%m-%d %H:%M"), "os.date() without a time reads the mock clock")
    local done = ui.settle(5)
    ui.check(not done, "settle reports a repeating timer as never done")
else
    ui.check(math.abs(os.time() - t0) <= 2, "without KT_MOCK_CLOCK os.time() is the real clock")
    ui.timers(3)
    ui.check(#S.ticks >= 3, "the repeating clock timer keeps running: " .. #S.ticks)
end
-- 6. a leaking timer is capped and reported, the run goes on
ui.press("^button Leak$")
ui.timers(14)
ui.check(S.leaks < 20000, "the timer queue is capped: " .. S.leaks)
local noted = false
for _, n in ipairs(ui.notes) do if n:find("timers pending") then noted = true end end
ui.check(noted, "the timer cap is reported in a NOTE")
print("mocktest: " .. #S.taps .. " taps, " .. S.moves .. " moves, " .. #S.ticks .. " ticks, " .. S.leaks .. " leak runs" .. (clock and (", clock " .. os.date("%H:%M", ui.now())) or ""))
