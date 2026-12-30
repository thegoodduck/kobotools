-- Scripted UI test (ktmock): amounts typed with a decimal comma are added; unreadable ones get a message.
local ui = ...
local K = require("ktkit")
local seen = {}
for _, f in ipairs({ "drawText", "drawTextL", "drawWrapped" }) do
    local o = K[f]
    K[f] = function(bb, t, ...) seen[#seen + 1] = tostring(t) return o(bb, t, ...) end
end
local function drew(s) seen = {} ui.paint() for _, t in ipairs(seen) do if t:find(s, 1, true) then return true end end return false end
local function top() return ui.shown[#ui.shown] end
local function typeIn(...) local w, a = top(), { ... } if w.fields then for i, v in pairs(a) do w.fields[i].text = v end else w.input = a[1] end end
local function message(p) local w = top() return w and w.__name == "InfoMessage" and tostring(w.text):find(p, 1, true) end
local function closeMessage() local w = top() if w and w.__name == "InfoMessage" then require("ui/uimanager"):close(w) end end

ui.press("＋ Jar"); typeIn("Bike", "1 234,50"); ui.press("^button Save$")
ui.check(drew("Bike"), "new jar shown")
ui.check(drew("1234.50"), "goal typed as 1 234,50 is 1234.50")
ui.press("Add money"); typeIn("12,50"); ui.press("^button OK$")
ui.check(drew("12.50 / 1234.50"), "12,50 added as 12.50")
ui.press("Add money"); typeIn("12,5,0"); ui.press("^button OK$")
ui.check(message("must be a number"), "an unreadable amount gets a message")
closeMessage()
ui.check(drew("12.50 / 1234.50"), "and adds nothing")
ui.press("Add money"); typeIn("-2,5"); ui.press("^button OK$")
ui.check(drew("10 / 1234.50"), "-2,5 takes 2.50 out")
ui.press("＋ Jar"); typeIn("Trip", "lots"); ui.press("^button Save$")
ui.check(message("Goal amount"), "an unreadable goal names its field")
closeMessage()
ui.check(not drew("Trip"), "and makes no jar")
