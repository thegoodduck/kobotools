-- Scripted UI test (ktmock): numbers typed with a decimal comma (K.num): spending of 12,50 and a limit of 99,90.
APP = "budget"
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
ui.tapBoard(0.5, 0.05); typeIn("12,50"); ui.press("^button OK$") -- Groceries
local sp = saved("spend")
ui.check(sp[#sp] and near(sp[#sp].amount, 12.5), "12,50 spent is 12.5")
ui.tapBoard(0.5, 0.05); typeIn("12,5,0"); ui.press("^button OK$")
ui.check(message("“Spend in Groceries” must be a number"), "an unreadable amount gets a message"); closeTop()
ui.check(#saved("spend") == #sp, "and adds nothing")
ui.press("＋ Category"); typeIn("Books", "99,90"); ui.press("^button Save$")
local c = saved("cats"); ui.check(c[#c].name == "Books" and near(c[#c].limit, 99.9), "a limit typed as 99,90")
