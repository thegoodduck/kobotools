-- Subscriptions: Track subscriptions and their monthly and yearly cost

-- ENGINE START
-- billing period typed in the free-text "Per" field. Only exactly "year" / "week" used to count,
-- so "Year", "yearly" or "annual" were taken as monthly and the total was 12 times too high.
local function period(per)
    local p = tostring(per or ""):lower():gsub("^%s+", "")
    if p:match("^semi") or p:match("^half") or p:match("^6 ?mo") then return "half" end  -- semi-annual
    if p:match("^y") or p:match("^an") or p:match("^12 ?mo") then return "year" end -- year(ly), annual, an/année
    if p:match("^w") or p:match("^sem") or p:match("^7 ?d") then return "week" end    -- week(ly), semaine
    if p:match("^q") or p:match("^tri") or p:match("^3 ?mo") then return "quarter" end -- quarter(ly), trimestre
    if p:match("^d") or p:match("^jour") then return "day" end                          -- day, daily, jour
    return "month"
end
local function monthly(r)
    local c, p = tonumber(r.cost) or 0, period(r.per)
    if p == "year" then return c / 12 elseif p == "week" then return c * 52 / 12
    elseif p == "quarter" then return c / 3 elseif p == "half" then return c / 6 elseif p == "day" then return c * 365 / 12 end
    return c
end
local function isLeap(y) return (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0 end
local MDAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local function monthDays(y, m) return (m == 2 and isLeap(y)) and 29 or MDAYS[m] end
local function dayNum(y, m, d) -- days since 1970-01-01 (proleptic Gregorian)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end
local function civil(z)
    z = z + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    return yoe + era * 400 + (m <= 2 and 1 or 0), m, d
end
local function ymdOf(y, m, d) return string.format("%04d-%02d-%02d", y, m, d) end
local MONTHS = { month = 1, quarter = 3, half = 6, year = 12 }
-- the next renewal on or after today ("YYYY-MM-DD"), from the date typed and the billing period. The
-- typed date stays as it is: a monthly renewal typed as 2026-03-15 shows 2027-01-15 on 2026-12-30.
-- Month steps keep the typed day, or the month's last day when it is shorter (31 Jan -> 28 Feb ->
-- 31 Mar; 29 Feb 2024 yearly -> 28 Feb 2025 ... 29 Feb 2028). nil when the date can't be read.
local function nextRenewal(renew, per, today)
    local y, m, d = tostring(renew or ""):match("^%s*(%d%d%d%d)-(%d%d?)-(%d%d?)%s*$")
    local ty, tm, td = tostring(today or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y or not ty then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if m < 1 or m > 12 or d < 1 or d > monthDays(y, m) then return nil end
    local start, now = dayNum(y, m, d), dayNum(tonumber(ty), tonumber(tm), tonumber(td))
    if start >= now then return ymdOf(y, m, d) end
    local p = period(per)
    if p == "day" then return ymdOf(civil(now)) end
    if p == "week" then return ymdOf(civil(start + math.ceil((now - start) / 7) * 7)) end
    local step = MONTHS[p] or 1
    -- whole steps from the typed month to today's month, then one more if that one is still before today
    local k = math.floor(((tonumber(ty) - y) * 12 + (tonumber(tm) - m)) / step)
    for _ = 1, 2 do
        local mm = m - 1 + k * step
        local yy, mo = y + math.floor(mm / 12), mm % 12 + 1
        local dd = math.min(d, monthDays(yy, mo))
        if dayNum(yy, mo, dd) >= now then return ymdOf(yy, mo, dd) end
        k = k + 1
    end
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.records{ app = "subs", title = "Subscriptions", noun = "subscription", on_close = on_close,
        fields = { { key = "name", label = "Service" }, { key = "cost", label = "Cost", num = true, default = 9.99 }, { key = "per", label = "Per (month/year/week/quarter)", default = "month" },
            { key = "renew", label = "Next renewal YYYY-MM-DD", default = "" } },
        -- the next renewal from today; a date that can't be read is shown as it was typed
        text = function(r) return r.name .. (r.renew ~= "" and ("  · renews " .. (nextRenewal(r.renew, r.per, K.today()) or r.renew)) or "") end,
        mandatory = function(r) return string.format("%.2f/mo", monthly(r)) end,
        sort = function(a, b) return monthly(a) > monthly(b) end,
        summary = function(recs) local s = 0 for _, r in ipairs(recs) do s = s + monthly(r) end return string.format("Total %.2f per month = %.2f per year", s, s * 12) end,
    }
end
