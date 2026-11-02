-- Birthdays: Birthdays and anniversaries with days-until countdown and ages
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.birthdays = function(on_close)
    local K = require("ktkit")
    local function nextIn(r)
        local m, d = tostring(r.date or ""):match("(%d+)-(%d+)$")
        if not m then return 999 end
        local now = os.date("*t")
        local t = os.time{ year = now.year, month = tonumber(m), day = tonumber(d), hour = 12 }
        local today = os.time{ year = now.year, month = now.month, day = now.day, hour = 12 }
        local diff = math.floor((t - today) / 86400 + 0.5)
        if diff < 0 then diff = math.floor((os.time{ year = now.year + 1, month = tonumber(m), day = tonumber(d), hour = 12 } - today) / 86400 + 0.5) end
        return diff
    end
    K.records{ app = "birthdays", title = "Birthdays", noun = "birthday", on_close = on_close,
        fields = { { key = "name", label = "Name" }, { key = "date", label = "Date YYYY-MM-DD (or MM-DD)", hint = "1990-05-17" }, { key = "kind", label = "Kind (birthday/anniversary)", default = "birthday" } },
        text = function(r)
            local n = nextIn(r)
            local y, mo, d = tostring(r.date):match("^(%d%d%d%d)-(%d+)-(%d+)")
            local age = ""
            if y then
                local now = os.date("*t")
                local passed = (tonumber(mo) < now.month) or (tonumber(mo) == now.month and tonumber(d) < now.day)
                age = " turns " .. (now.year + (passed and 1 or 0) - tonumber(y))
            end
            return (n == 0 and "★ TODAY: " or "") .. r.name .. age
        end,
        mandatory = function(r) local n = nextIn(r); return n == 0 and "today" or (n .. " d") end,
        sort = function(a, b) return nextIn(a) < nextIn(b) end,
        summary = function(recs)
            local soon = {}
            for _, r in ipairs(recs) do if nextIn(r) <= 30 then soon[#soon + 1] = r.name .. " (" .. nextIn(r) .. "d)" end end
            return #soon > 0 and ("Next 30 days: " .. table.concat(soon, ", ")) or "Nothing in the next 30 days"
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_birthdays", is_doc_only = false }
