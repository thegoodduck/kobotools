-- Scripted UI test (ktmock). With KT_BOOK_SEEDED=1 the caller seeded "Dune", finished 2026-03-14:
-- tapping Reading then Finished must give the March date back, not today's.
local ui = ...
local function has(pat)
    local out, seen = {}, {}
    local function walk(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 60 then return end
        seen[w] = true
        if type(w.text) == "string" then out[#out + 1] = w.text end
        for k, v in pairs(w) do if type(v) == "table" and k ~= "parent" then walk(v, depth + 1) end end
    end
    ui.paint()
    for _, w in ipairs(ui.shown) do walk(w, 0) end
    return table.concat(out, "|"):find(pat, 1, true) ~= nil
end
-- ktui buttons are not KOReader Buttons: find one by its text (or the first list row when text is
-- nil) after a paint and tap its centre
local function tapBtn(text)
    ui.paint()
    local found, seen = nil, {}
    local function walk(w, depth)
        if found or type(w) ~= "table" or seen[w] or depth > 60 then return end
        seen[w] = true
        if type(w.o) == "table" and w.o.cb and w.dimen and w.dimen.x and (w.o.text == text or (text == nil and w.o.align == "left")) then found = w return end
        for k, v in pairs(w) do if type(v) == "table" and k ~= "parent" then walk(v, depth + 1) end end
    end
    for _, w in ipairs(ui.shown) do walk(w, 0) end
    if not found then ui.check(false, "no ktui button " .. tostring(text)) return end
    ui.tap(found.dimen.x + math.floor(found.dimen.w / 2), found.dimen.y + math.floor(found.dimen.h / 2))
end
if os.getenv("KT_BOOK_SEEDED") == "1" then
    ui.check(has("2026-03-14"), "list shows the finish date")
    tapBtn(nil)
    ui.check(has("Finished 2026-03-14"), "detail view")
    tapBtn("Reading")
    ui.check(not has("Finished 2026-03-14"), "no date while reading")
    tapBtn("Finished")
    ui.check(has("Finished 2026-03-14"), "date back after the mis-tap")
    tapBtn("< Back")
end
tapBtn("Stats")
ui.check(has("Finished per month"), "stats view")
