-- Scripted UI test (ktmock). The data dir is seeded by the caller only when KT_CHORES_SEEDED=1:
-- old-style ticks {"53_1" = true, "1_2" = true} (Dishes ticked this week, Vacuum in Jan 2026).
local ui = ...
local function has(pat) return table.concat(ui.labels(), "|"):find(pat, 1, true) ~= nil end
local seeded = os.getenv("KT_CHORES_SEEDED") == "1"
ui.check(has("Next week ▶"), "next week item")
if seeded and os.date("%G-W%V") == "2026-W53" then
    ui.check(has("☑ Dishes"), "this week's old-style tick still shows")
    ui.check(has("☐ Vacuum"), "January's tick does not show in week 53")
end
ui.press("Next week ▶")
ui.check(has("☐ Dishes") and has("☐ Vacuum"), "next week starts unticked")
ui.press("☐ Dishes")
ui.check(has("☑ Dishes"), "tick next week")
ui.press("◀ Previous week")
if seeded and os.date("%G-W%V") == "2026-W53" then ui.check(has("☑ Dishes"), "back to this week keeps its tick") end
