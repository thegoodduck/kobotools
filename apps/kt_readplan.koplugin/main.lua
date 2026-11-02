-- Reading Plan: Pages per day to finish a book by a date, with progress log
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.readplan = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "readplan", title = "Reading Plan", on_close = on_close,
        inputs = { { key = "book", label = "Book", default = "My book" }, { key = "total", label = "Total pages", default = 320, num = true },
            { key = "cur", label = "Current page", default = 1, num = true }, { key = "due", label = "Finish by (YYYY-MM-DD)", default = K.ymd(K.dayNum(K.today()) + 14) },
            { key = "speed", label = "Your speed (pages/hour)", default = 40, num = true } },
        compute = function(v)
            local left = math.max(0, (v.total or 0) - (v.cur or 0))
            local days = (K.dayNum(v.due) or K.dayNum(K.today())) - K.dayNum(K.today())
            local out = { { "Pages left", left }, { "Progress", K.fmt((v.cur or 0) / math.max(1, v.total) * 100, 1) .. "%" } }
            if days <= 0 then out[#out + 1] = { "Deadline", "today or passed!" }
            else
                local ppd = left / days
                out[#out + 1] = { "Days left", days }
                out[#out + 1] = { "Pages per day", math.ceil(ppd) }
                out[#out + 1] = { "Minutes per day", math.ceil(ppd / math.max(1, v.speed) * 60) }
            end
            out[#out + 1] = { "Total reading time left", K.fmt(left / math.max(1, v.speed), 1) .. " h" }
            for _, n in ipairs({ 10, 20, 30, 50 }) do out[#out + 1] = { "At " .. n .. " pages/day finish", K.ymd(K.dayNum(K.today()) + math.ceil(left / n)) } end
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_readplan", is_doc_only = false }
