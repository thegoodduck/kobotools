-- Gratitude Journal: Three good things each day, with a random memory from the past
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gratitude = function(on_close)
    local K = require("ktkit")
    K.records{ app = "gratitude", title = "Gratitude Journal", noun = "entry", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, { key = "a", label = "Good thing 1" }, { key = "b", label = "Good thing 2" }, { key = "c", label = "Good thing 3" } },
        text = function(r) return r.date .. ": " .. (r.a or "") end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        summary = function(recs)
            if #recs == 0 then return "Write three good things about today" end
            local streak, d = 0, K.dayNum(K.today())
            local have = {} for _, r in ipairs(recs) do have[r.date] = true end
            while have[K.ymd(d)] do streak = streak + 1; d = d - 1 end
            return #recs .. " entries · streak " .. streak .. " days · tap for a random memory"
        end,
        on_summary = function(recs)
            if #recs == 0 then return end
            local r = recs[math.random(#recs)]
            K.viewer("From " .. r.date, "• " .. (r.a or "") .. "\n• " .. (r.b or "") .. "\n• " .. (r.c or ""), { font_size = 32 })
        end,
        actions = { { text = "Read entry", fn = function(r) K.viewer(r.date, "• " .. (r.a or "") .. "\n• " .. (r.b or "") .. "\n• " .. (r.c or ""), { font_size = 32 }) end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gratitude", is_doc_only = false }
