-- Scripted UI test (ktmock): numbers typed with a decimal comma (K.num): a key result's values typed with decimal commas.
APP = "okrs"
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
ui.tapBoard(0.5, 0.27) -- "Books finished"
typeIn("3,5", "12,5"); ui.press("^button Save$")
local kr = saved("objs")[1].krs[1]
ui.check(near(kr.cur, 3.5) and near(kr.target, 12.5), "3,5 / 12,5 are 3.5 / 12.5")
ui.tapBoard(0.5, 0.27)
typeIn("x", "12"); ui.press("^button Save$")
ui.check(message("“Current value” must be a number"), "an unreadable value gets a message"); closeTop()
ui.check(near(saved("objs")[1].krs[1].cur, 3.5), "and changes nothing")
