-- Scripted UI test (ktmock): numbers typed with a decimal comma (K.num): an expense of 12,50.
APP = "splitbills"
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
ui.press("＋ Expense"); ui.press("^button Ana$"); typeIn("Lunch", "12,50"); ui.press("^button Save$")
local it = saved("s").items
ui.check(it[#it] and near(it[#it].amt, 12.5), "an amount typed as 12,50 is 12.5")
ui.press("＋ Expense"); ui.press("^button Ben$"); typeIn("Taxi", "12.5.0"); ui.press("^button Save$")
ui.check(message("“Amount” must be a number"), "an unreadable amount names the field"); closeTop()
ui.check(#saved("s").items == #it, "and adds nothing")
