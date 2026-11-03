-- Salary Converter: Convert pay between hourly, daily, weekly, monthly and yearly, with overtime and time off
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.salary = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "salary", title = "Salary Converter", on_close = on_close, inputs = {
        { key = "amt", label = "Pay amount", default = 25, num = true },
        { key = "per", label = "Per", default = "hour", choices = { "hour", "day", "week", "month", "year" } },
        { key = "hpw", label = "Hours per week", default = 40, num = true },
        { key = "dpw", label = "Days per week", default = 5, num = true },
        { key = "wks", label = "Paid weeks per year", default = 52, num = true },
        { key = "ot", label = "Overtime hours per week (×1.5)", default = 0, num = true },
    }, compute = function(v)
        local hpy = v.hpw * v.wks
        local yearly
        if v.per == "hour" then yearly = v.amt * hpy
        elseif v.per == "day" then yearly = v.amt * v.dpw * v.wks
        elseif v.per == "week" then yearly = v.amt * v.wks
        elseif v.per == "month" then yearly = v.amt * 12
        else yearly = v.amt end
        local hourly = yearly / math.max(1, hpy)
        local ot = hourly * 1.5 * v.ot * v.wks
        return {
            { "Hourly", K.fmt(hourly, 2) }, { "Daily", K.fmt(yearly / math.max(1, v.dpw * v.wks), 2) }, { "Weekly", K.fmt(yearly / math.max(1, v.wks), 2) },
            { "Every two weeks", K.fmt(yearly / math.max(1, v.wks) * 2, 2) }, { "Monthly", K.fmt(yearly / 12, 2) }, { "Yearly", K.fmt(yearly, 2) },
            { "Overtime per year", K.fmt(ot, 2) .. " (yearly with overtime " .. K.fmt(yearly + ot, 2) .. ")" },
            { "Per minute worked", K.fmt(hourly / 60, 3) },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_salary", is_doc_only = false }
