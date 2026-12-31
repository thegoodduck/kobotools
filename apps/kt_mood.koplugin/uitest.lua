-- Scripted UI test (ktmock): browsing back a year says which year is shown; logging a mood returns.
local ui = ...
local function has(pat) -- any text in the shown widgets (status line included)
    local out, seen = {}, {}
    local function walk(w, depth)
        if type(w) ~= "table" or seen[w] or depth > 40 then return end
        seen[w] = true
        if type(w.text) == "string" then out[#out + 1] = w.text end
        for k, v in pairs(w) do if type(v) == "table" and k ~= "parent" then walk(v, depth + 1) end end
    end
    ui.paint()
    for _, w in ipairs(ui.shown) do walk(w, 0) end
    return table.concat(out, "|"):find(pat, 1, true) ~= nil
end
local y = tonumber(os.date("%Y"))
ui.press("◀ Year")
ui.check(has("Showing " .. (y - 1)), "status names last year")
ui.press("◀ Year")
ui.check(has("Showing " .. (y - 2)), "status names the year before")
ui.press("Good")
ui.check(has("Today: Good"), "logged today")
ui.press("◀ Year")
ui.check(has("Showing " .. (y - 1)), "logging went back to this year first")
ui.press("This year")
ui.check(has("Today: Good"), "back on this year")
