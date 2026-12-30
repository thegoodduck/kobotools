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
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.records{ app = "subs", title = "Subscriptions", noun = "subscription", on_close = on_close,
        fields = { { key = "name", label = "Service" }, { key = "cost", label = "Cost", num = true, default = 9.99 }, { key = "per", label = "Per (month/year/week/quarter)", default = "month" },
            { key = "renew", label = "Next renewal YYYY-MM-DD", default = "" } },
        text = function(r) return r.name .. (r.renew ~= "" and ("  · renews " .. r.renew) or "") end,
        mandatory = function(r) return string.format("%.2f/mo", monthly(r)) end,
        sort = function(a, b) return monthly(a) > monthly(b) end,
        summary = function(recs) local s = 0 for _, r in ipairs(recs) do s = s + monthly(r) end return string.format("Total %.2f per month = %.2f per year", s, s * 12) end,
    }
end
