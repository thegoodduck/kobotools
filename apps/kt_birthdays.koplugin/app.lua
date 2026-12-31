-- Birthdays: Birthdays and anniversaries with days-until countdown and ages
-- ENGINE START
-- days since 1970-01-01 for a calendar date (pure arithmetic: no time zone or DST effects;
-- a day past the month's end runs on into the next month, like os.time)
local function civil(y, m, d)
    y = (m <= 2) and y - 1 or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end
local function isLeap(y) return y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0) end
-- the day the date is celebrated in `year`: Feb 29 falls on Mar 1 in other years
local function occurrence(mo, da, year)
    if mo == 2 and da == 29 and not isLeap(year) then return civil(year, 3, 1) end
    return civil(year, mo, da)
end
-- "YYYY-MM-DD" or "MM-DD" seen on y-m-d -> days until the next celebration (0 = today; 999 if
-- the date can't be read), the year of that celebration, and the age reached then (nil without a year)
local function nextIn(date, y, m, d)
    date = tostring(date or "")
    local mo, da = date:match("(%d+)-(%d+)%s*$")
    mo, da = tonumber(mo), tonumber(da)
    if not mo or mo < 1 or mo > 12 or da < 1 or da > 31 then return 999 end
    local today = civil(y, m, d)
    local yr = y
    local t = occurrence(mo, da, yr)
    if t < today then yr = y + 1; t = occurrence(mo, da, yr) end
    local born = tonumber(date:match("^%s*(%d%d%d%d)%-%d+%-%d+"))
    return t - today, yr, born and (yr - born) or nil
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    local function upcoming(r)
        local now = os.date("*t")
        return nextIn(r.date, now.year, now.month, now.day)
    end
    K.records{ app = "birthdays", title = "Birthdays", noun = "birthday", on_close = on_close,
        fields = { { key = "name", label = "Name" }, { key = "date", label = "Date YYYY-MM-DD (or MM-DD)", hint = "1990-05-17" }, { key = "kind", label = "Kind (birthday/anniversary)", default = "birthday" } },
        text = function(r)
            local n, _, age = upcoming(r)
            return (n == 0 and "★ TODAY: " or "") .. r.name .. (age and (" turns " .. age) or "")
        end,
        mandatory = function(r) local n = upcoming(r); return n == 0 and "today" or n == 999 and "?" or (n .. " d") end,
        sort = function(a, b) return upcoming(a) < upcoming(b) end,
        summary = function(recs)
            local soon = {}
            for _, r in ipairs(recs) do local n = upcoming(r); if n <= 30 then soon[#soon + 1] = r.name .. " (" .. n .. "d)" end end
            return #soon > 0 and ("Next 30 days: " .. table.concat(soon, ", ")) or "Nothing in the next 30 days"
        end,
    }
end
