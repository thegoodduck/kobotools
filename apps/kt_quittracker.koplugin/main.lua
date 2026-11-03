-- Quit Tracker: Days since you quit a habit, money saved and milestones, for several habits
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.quittracker = function(on_close)
    local K = require("ktkit")
    local function since(r) return K.dayNum(K.today()) - (K.dayNum(r.date) or K.dayNum(K.today())) end
    local MIL = { 1, 3, 7, 14, 30, 60, 90, 180, 365, 730, 1000 }
    K.records{ app = "quittracker", title = "Quit Tracker", noun = "habit", on_close = on_close,
        fields = { { key = "name", label = "Habit you quit" }, { key = "date", label = "Quit date YYYY-MM-DD", default = K.today }, { key = "cost", label = "Money saved per day", num = true, default = 5 } },
        text = function(r) return r.name .. "  — " .. since(r) .. " days" end,
        mandatory = function(r) return "saved " .. K.fmt(since(r) * (r.cost or 0), 0) end,
        sort = function(a, b) return since(a) > since(b) end,
        summary = function(recs)
            if #recs == 0 then return "Add a habit you've quit" end
            local s = 0 for _, r in ipairs(recs) do s = s + since(r) * (r.cost or 0) end
            return "Total saved: " .. K.fmt(s, 2)
        end,
        actions = { { text = "Milestones", fn = function(r)
            local d = since(r)
            local t = {}
            for _, m in ipairs(MIL) do t[#t + 1] = (d >= m and "★ " or "☆ ") .. m .. " days" .. (d < m and ("  (in " .. (m - d) .. " d)") or "") end
            K.viewer(r.name, string.format("%d days free since %s\n%.1f weeks · %.1f months\nSaved %s\n\n%s", d, r.date, d / 7, d / 30.4, K.fmt(d * (r.cost or 0), 2), table.concat(t, "\n")), { font_size = 30 })
        end }, { text = "Slipped — restart today", fn = function(r) r.date = K.today() end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_quittracker", is_doc_only = false }
