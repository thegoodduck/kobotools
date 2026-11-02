-- Wishlist: Things you want, gift ideas for others, with prices and links
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wishlist = function(on_close)
    local K = require("ktkit")
    K.records{ app = "wishlist", title = "Wishlist & Gifts", noun = "item", on_close = on_close,
        fields = { { key = "item", label = "Item" }, { key = "who", label = "For (me / name)", default = "me" }, { key = "price", label = "Price", num = true, default = 0 },
            { key = "where", label = "Where / link", default = "" }, { key = "prio", label = "Priority 1-3", num = true, default = 2 } },
        text = function(r) return string.rep("★", r.prio or 1) .. " " .. r.item .. ((r.who ~= "me" and r.who ~= "") and (" → " .. r.who) or "") end,
        mandatory = function(r) return (r.price or 0) > 0 and K.fmt(r.price, 2) or nil end,
        sort = function(a, b) if (a.prio or 0) ~= (b.prio or 0) then return (a.prio or 0) > (b.prio or 0) end return (a.item or "") < (b.item or "") end,
        summary = function(recs) local s = 0 for _, r in ipairs(recs) do s = s + (r.price or 0) end return #recs .. " items · total " .. K.fmt(s, 2) end,
        actions = { { text = "Open link in Lite Web", fn = function(r) if (r.where or ""):find("%.") then K.web(r.where:find("^http") and r.where or ("https://" .. r.where)) end end },
            { text = "Got it! (remove)", fn = function(r, recs) for i, x in ipairs(recs) do if x == r then table.remove(recs, i) end end end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wishlist", is_doc_only = false }
