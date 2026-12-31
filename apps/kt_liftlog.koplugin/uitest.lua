-- Scripted UI test (ktmock): numbers typed with a decimal comma (K.num): a weight typed as 12,50 is 12.5; unreadable entries get a message.
APP = "liftlog"
local ui = ...
local K = require("ktkit")
local seen, views = {}, {}
for _, f in ipairs({ "drawText", "drawTextL", "drawWrapped" }) do
    local o = K[f]
    K[f] = function(bb, t, ...) seen[#seen + 1] = tostring(t) return o(bb, t, ...) end
end
local ov = K.viewer
K.viewer = function(title, t, ...) views[#views + 1] = tostring(title) .. "\n" .. tostring(t) return ov(title, t, ...) end
local function drew(s) seen = {} ui.paint() for _, t in ipairs(seen) do if t:find(s, 1, true) then return true end end return false end
local function viewed(s) for _, t in ipairs(views) do if t:find(s, 1, true) then return true end end return false end
local function top() return ui.shown[#ui.shown] end
local function typeIn(...) local w, a = top(), { ... } if w.fields then for i, v in pairs(a) do w.fields[i].text = v end else w.input = a[1] end end
local function message(p) local w = top() return w and w.__name == "InfoMessage" and tostring(w.text):find(p, 1, true) end
local function closeTop() local w = top() if w and (w.__name == "InfoMessage" or w.__name == "TextViewer") then require("ui/uimanager"):close(w) end end
local function saved(key) return K.settings(APP):readSetting(key) end
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-9 end
ui.press("＋ Set"); typeIn("12,50", "5"); ui.press("^button Save$")
ui.check(drew("12.5 × 5"), "a weight typed as 12,50 is 12.5")
local n = #saved("s").sets
ui.press("＋ Set"); typeIn("12,5,0", "5"); ui.press("^button Save$")
ui.check(message("“Weight” must be a number"), "an unreadable weight gets a message"); closeTop()
ui.press("＋ Set"); typeIn("60", "5,5"); ui.press("^button Save$")
ui.check(message("“Reps” must be a whole number"), "reps must be whole"); closeTop()
ui.check(#saved("s").sets == n, "neither was saved")
ui.press("Plates…"); typeIn("62,5"); ui.press("^button OK$")
ui.check(viewed("20 + 1.25 kg on each side"), "62,5 kg is 20 + 1.25 per side"); closeTop()
ui.press("Plates…"); typeIn("15"); ui.press("^button OK$")
ui.check(message("20 kg"), "a target under the bar says so"); closeTop()
