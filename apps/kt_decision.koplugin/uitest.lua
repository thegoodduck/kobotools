-- Scripted UI test (ktmock): numbers typed with a decimal comma (K.num): a score of 7,5 and a whole-number weight.
APP = "decision"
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
ui.press("★ Option A"); ui.press("^button Cost"); typeIn("7,5"); ui.press("^button OK$")
ui.check(near(saved("d").scores["1_1"], 7.5), "a score typed as 7,5 is 7.5")
ui.press("★ Option A"); ui.press("^button Cost"); typeIn("good"); ui.press("^button OK$")
ui.check(message("must be a number"), "an unreadable score gets a message"); closeTop()
ui.check(near(saved("d").scores["1_1"], 7.5), "and the score is kept")
ui.press("Criteria:"); ui.press("^button Cost"); typeIn("Cost", "2,5"); ui.press("^button Save$")
ui.check(message("“Weight 1–5” must be a whole number"), "a weight must be whole"); closeTop()
ui.check(saved("d").criteria[1].w == 3, "and the weight is kept")
