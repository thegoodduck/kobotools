-- Quote Book: Save memorable quotes from your reading with book, author and page; browse at random
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.quotebook = function(on_close)
    local K = require("ktkit")
    K.records{ app = "quotebook", title = "Quote Book", noun = "quote", on_close = on_close,
        fields = { { key = "q", label = "Quote" }, { key = "book", label = "Book" }, { key = "author", label = "Author" }, { key = "page", label = "Page", default = "" } },
        text = function(r) return "“" .. (r.q or ""):sub(1, 70) .. "”" end,
        mandatory = function(r) return r.author end,
        sort = function(a, b) return (a.created or 0) > (b.created or 0) end,
        summary = function(recs) return #recs > 0 and (#recs .. " quotes · tap for a random one") or "Save your first quote" end,
        on_summary = function(recs) if #recs > 0 then local r = recs[math.random(#recs)]; K.viewer(r.book or "Quote", "“" .. r.q .. "”\n\n— " .. (r.author or "") .. ((r.book or "") ~= "" and (", " .. r.book) or "") .. ((r.page or "") ~= "" and (", p. " .. r.page) or ""), { font_size = 34 }) end end,
        actions = { { text = "Read", fn = function(r) K.viewer(r.book or "Quote", "“" .. r.q .. "”\n\n— " .. (r.author or "") .. ", " .. (r.book or ""), { font_size = 34 }) end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_quotebook", is_doc_only = false }
