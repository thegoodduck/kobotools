-- Warranties: Remember what's still under warranty: purchase date, length, store and receipts note
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.warranties = function(on_close)
    local K = require("ktkit")
    local st = K.settings("warranties")
    local items = st:readSetting("items") or {}
    local page = 1
    local PER = 8
    local G
    local function save() st:saveSetting("items", items); st:flush() end
    local function expiry(it)
        local y, m, d = it.bought:match("(%d+)-(%d+)-(%d+)")
        if not y then return nil end
        local t = os.time{ year = tonumber(y), month = tonumber(m) + (tonumber(it.months) or 12), day = tonumber(d), hour = 12 }
        return math.floor(t / 86400)
    end
    local function left(it) local e = expiry(it); return e and (e - K.dayNum(K.today())) or -99999 end
    local function paint(bb, x, y, w, h)
        table.sort(items, function(a, b) return left(a) < left(b) end)
        if #items == 0 then K.empty(bb, x, y, w, h, "✓", "No warranties tracked", "Tap ＋ Add with what you bought, when, and for how long it is covered; expiring ones come first.") return end
        local pages = math.max(1, math.ceil(#items / PER))
        page = math.min(page, pages)
        local rh = math.floor((h - 40) / PER)
        for k = 1, PER do
            local it = items[(page - 1) * PER + k]
            if not it then break end
            local ry = y + (k - 1) * rh
            local d = left(it)
            local c = d < 0 and K.GRAY or (d <= 30 and K.C.orange or (d <= 90 and K.C.yellow or K.C.green))
            local status = d < 0 and "expired" or (d < 60 and (d .. " days left") or (math.floor(d / 30.4) .. " months left"))
            K.rbox(bb, x + 14, ry + 6, w - 28, rh - 12, K.WHITE, c, 4, 14)
            -- progress of the warranty period used
            local total = (tonumber(it.months) or 12) * 30.4
            local used = K.clamp(1 - d / total, 0, 1)
            K.fill(bb, x + 30, ry + rh - 22, math.floor((w - 60) * used), 6, c)
            K.drawTextL(bb, it.name, 28, x + 30, ry + 14, d < 0 and K.GRAY or K.BLACK, true)
            K.drawTextL(bb, string.format("bought %s%s · %s months", it.bought, (it.store and it.store ~= "") and (" at " .. it.store) or "", tostring(it.months)), 20, x + 30, ry + 50, K.DARK)
            K.drawTextL(bb, status, 24, x + w - 40 - K.textWidth(status, 24, true), ry + 18, c, true)
        end
        K.drawText(bb, "Page " .. page .. " / " .. pages, 22, x, y + h - 34, w, 30, K.DARK)
    end
    local function edit(it)
        local new = not it
        it = it or { name = "", bought = K.today(), months = 12, store = "", note = "" }
        K.form(new and "New purchase" or "Edit", { { "Item", it.name }, { "Bought (YYYY-MM-DD)", it.bought }, { "Warranty months", it.months, num = true }, { "Store", it.store }, { "Note (serial, receipt location…)", it.note } }, function(v)
            if v[1] == "" or not K.dayNum(v[2]) then K.info("Enter an item and a date like 2026-11-02.") return end
            it.name, it.bought, it.months, it.store, it.note = v[1], v[2], tonumber(v[3]) or 12, v[4], v[5]
            if new then items[#items + 1] = it end
            save(); G.redraw()
        end)
    end
    local function tap(tx, ty)
        local rh = math.floor((G.bh - 40) / PER)
        local idx = (page - 1) * PER + math.floor(ty / rh) + 1
        local it = items[idx]
        if not it then return end
        K.choose(it.name, { "Details", "Edit", "Delete" }, function(j)
            if j == 1 then local e = expiry(it); K.viewer(it.name, string.format("Bought: %s\nStore: %s\nWarranty: %s months\nExpires: %s\n\n%s", it.bought, it.store or "", tostring(it.months), e and K.ymd(e) or "?", it.note or ""))
            elseif j == 2 then edit(it)
            else K.confirm("Delete " .. it.name .. "?", function() table.remove(items, idx); save(); G.redraw() end, "Delete") end
        end)
    end
    G = K.game{ title = "Warranties", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Add", callback = function() edit(nil) end }, { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() page = page + 1; G.redraw() end } } } }
    G.set("Expiring soonest at the top"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_warranties", is_doc_only = false }
