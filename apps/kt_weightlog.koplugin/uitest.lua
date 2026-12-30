-- Scripted UI test (ktmock): an old save (weights in kg, no unit) opens as before; switching to lb shows
-- and takes pounds while the file keeps kg; a height gives BMI for the latest weight.
local ui = ...
local UIManager = require("ui/uimanager")
local DATA = (os.getenv("KT_MOCK_DATA") or "") .. "/weightlog/"
local function has(s) return table.concat(ui.labels(), "|"):find(s, 1, true) ~= nil end
local function menu() for i = #ui.shown, 1, -1 do if ui.shown[i].item_table then return ui.shown[i] end end end
local function mand(text) for _, it in ipairs(menu().item_table) do if it.text == text then return it.mandatory end end end
local function top() return ui.shown[#ui.shown] end
local function saved() local ok, t = pcall(dofile, DATA .. "state.lua") return ok and t or {} end
-- a fresh start: kg
ui.check(has("Unit: kg"), "kg by default")
ui.check(has("Height: not set"), "no height yet")
-- reopen on an old save, written the way the app saved before units
for i = #ui.shown, 1, -1 do UIManager:close(ui.shown[i]) end
os.execute("mkdir -p '" .. DATA .. "'")
local f = assert(io.open(DATA .. "state.lua", "w"))
f:write('return { records = { { date = "2026-12-01", kg = 72.5, created = 1 }, { date = "2026-12-29", kg = 70, created = 2 } } }\n')
f:close()
_G.KT_APPS.weightlog(function() end)
ui.check(has("Now 70 kg, change -2.5 since 2026-12-01"), "old save reads as kg")
ui.check(mand("2026-12-01") == "72.5 kg", "entry in kg (got " .. tostring(mand("2026-12-01")) .. ")")
-- switch to lb
ui.press("^menu item Unit: kg")
ui.check(has("Unit: lb"), "unit switched")
ui.check(has("Now 154.3 lb, change -5.5 since"), "summary in lb")
ui.check(mand("2026-12-29") == "154.3 lb", "70 kg shows 154.3 lb (got " .. tostring(mand("2026-12-29")) .. ")")
-- edit an entry and save it unchanged: kg must stay exactly 70
ui.press("^menu item 2026%-12%-29")
ui.press("^button Edit$")
local form = top()
ui.check(form.fields and form.fields[2].text == "154.3", "edit form shows lb (got " .. tostring(form.fields and form.fields[2].text) .. ")")
ui.check(form.fields[2].description == "Weight (lb)", "field label in lb")
ui.press("^button Save$")
local recs = saved().records or {}
local kg70
for _, r in ipairs(recs) do if r.date == "2026-12-29" then kg70 = r.kg end ui.check(r.w == nil, "no shown-unit value saved") end
ui.check(kg70 == 70, "unchanged edit keeps 70 kg (got " .. tostring(kg70) .. ")")
-- add a weigh-in typed in lb
ui.press("Add weigh%-in")
form = top()
ui.check(form.fields[2].text == "154.3", "new entry defaults to the latest weight in lb")
form.fields[1].text = "2026-12-30"; form.fields[2].text = "150"
ui.press("^button Save$")
local kg150
for _, r in ipairs(saved().records or {}) do if r.date == "2026-12-30" then kg150 = r.kg end end
ui.check(kg150 and math.abs(kg150 - 68.04) < 0.01, "150 lb saved as 68.04 kg (got " .. tostring(kg150) .. ")")
ui.check(mand("2026-12-30") == "150 lb", "shows 150 lb")
-- height for BMI, in feet and inches in lb mode
ui.press("Height: not set")
top():setInputText("5'9")
ui.press("^button OK$")
ui.check(has("Height: 5'9\""), "height shown in feet and inches")
ui.check(has("Now 150 lb · BMI 22.2 healthy · -9.8 since 2026-12-01 ▸ chart"), "BMI for the latest weight")
ui.press("^menu item Unit: lb")
ui.check(has("Height: 175 cm"), "height in cm in kg mode")
ui.check(has("Now 68 kg · BMI 22.2 healthy"), "same BMI in kg mode")
-- a height that can't be read is refused
ui.press("Height: 175 cm")
top():setInputText("tall")
ui.press("^button OK$")
ui.check(top().__name == "InfoMessage", "bad height refused")
UIManager:close(top())
ui.check(has("Height: 175 cm"), "height kept")
-- reopen: unit and height are kept
for i = #ui.shown, 1, -1 do UIManager:close(ui.shown[i]) end
_G.KT_APPS.weightlog(function() end)
ui.check(has("Unit: kg") and has("Height: 175 cm") and has("BMI 22.2"), "settings kept after reopening")
