-- Jewish Calendar: Upcoming Jewish holidays, Rosh Chodesh, fast days and the Hebrew date, colour-coded (Hebcal)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hebcal = function(on_close)
    local K = require("ktkit")
    local CAT = { holiday = { "Holiday", K.C.blue }, roshchodesh = { "Rosh Chodesh", K.C.purple }, fast = { "Fast", K.C.brown }, modern = { "Modern", K.C.teal }, parashat = { "Torah portion", K.C.green }, minor = { "Minor", K.C.orange } }
    local items, G
    local page = 1
    local PER = 9
    local function load()
        K.work("Loading the Jewish calendar…", function()
            local a = K.getJSON("https://www.hebcal.com/hebcal?v=1&cfg=json&maj=on&min=on&mod=on&nx=on&ss=on&mf=on&s=on&year=now&month=x")
            local b = K.getJSON("https://www.hebcal.com/converter?cfg=json&g2h=1&strict=1&date=" .. K.today())
            return a, b
        end, function(a, b)
            if not a or not a.items then K.info("Could not reach Hebcal.") return end
            items = {}
            local today = K.today()
            for _, it in ipairs(a.items) do if (it.date or ""):sub(1, 10) >= today then items[#items + 1] = it end end
            page = 1
            G.set((b and b.hd and (b.hd .. " " .. (b.hm or "") .. " " .. (b.hy or "")) or "") .. (b and b.hebrew and ("  ·  " .. b.hebrew) or "")); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not items then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local rh = math.floor((h - 40) / PER)
        for k = 1, PER do
            local it = items[(page - 1) * PER + k]
            if not it then break end
            local ry = y + (k - 1) * rh
            local c = (CAT[it.category] or { "", K.GRAY })[2]
            local dn = K.dayNum(it.date:sub(1, 10))
            local days = dn - K.dayNum(K.today())
            K.rbox(bb, x + 12, ry + 4, w - 24, rh - 8, K.WHITE, c, 3, 14)
            K.rrect(bb, x + 12, ry + 4, 140, rh - 8, c, 14)
            K.drawText(bb, os.date("%d %b", dn * 86400 + 43200), 26, x + 12, ry + 6, 140, rh * 0.5, K.WHITE, true)
            K.drawText(bb, days == 0 and "today" or (days == 1 and "tomorrow" or ("in " .. days .. " d")), 18, x + 12, ry + rh * 0.5, 140, rh * 0.4, K.WHITE)
            K.drawTextL(bb, it.title, 26, x + 168, ry + 12, K.BLACK, true)
            K.drawTextL(bb, (it.hdate or "") .. "  ·  " .. ((CAT[it.category] or { it.category or "" })[1]), 18, x + 168, ry + rh - 36, c)
        end
        K.drawText(bb, "Page " .. page .. " / " .. math.max(1, math.ceil(#items / PER)), 20, x, y + h - 32, w, 28, K.DARK)
    end
    local function tap(tx, ty)
        if not items then return end
        local rh = math.floor((G.bh - 40) / PER)
        local it = items[(page - 1) * PER + math.floor(ty / rh) + 1]
        if it then K.viewer(it.title, (it.hdate or "") .. "\n" .. it.date:sub(1, 10) .. "\n\n" .. (it.memo or "") .. (it.link and ("\n\n" .. it.link) or ""), { font_size = 26 }) end
    end
    G = K.game{ title = "Jewish Calendar", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() if items then page = math.min(math.max(1, math.ceil(#items / PER)), page + 1) end G.redraw() end },
          { text = "Refresh", callback = load } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hebcal", is_doc_only = false }
