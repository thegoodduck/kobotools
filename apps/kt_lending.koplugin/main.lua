-- Lent & Borrowed: Remember money and things you lent or borrowed: who, what, since when, colour by age
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lending = function(on_close)
    local K = require("ktkit")
    local st = K.settings("lending")
    local items = st:readSetting("items") or {}
    local G
    local PER = 8
    local page = 1
    local function save() st:saveSetting("items", items); st:flush() end
    local function paint(bb, x, y, w, h)
        local lent, borrowed = 0, 0
        for _, it in ipairs(items) do if not it.back and tonumber(it.amt) then if it.dir == "lent" then lent = lent + tonumber(it.amt) else borrowed = borrowed + tonumber(it.amt) end end end
        K.drawText(bb, string.format("Others owe you %s · you owe %s", K.fmt(lent, 2), K.fmt(borrowed, 2)), 26, x, y + 4, w, 36, K.C.navy, true)
        local open = {}
        for _, it in ipairs(items) do if not it.back then open[#open + 1] = it end end
        if #open == 0 then K.drawText(bb, "Nothing outstanding ✓", 30, x, y, w, h, K.C.green, true) return end
        page = math.min(page, math.max(1, math.ceil(#open / PER)))
        local rh = math.floor((h - 80) / PER)
        for k = 1, PER do
            local it = open[(page - 1) * PER + k]
            if not it then break end
            local ry = y + 46 + (k - 1) * rh
            local age = K.dayNum(K.today()) - (K.dayNum(it.d) or K.dayNum(K.today()))
            local c = it.dir == "lent" and K.C.green or K.C.orange
            K.rbox(bb, x + 12, ry + 4, w - 24, rh - 8, K.WHITE, c, 4, 14)
            K.rrect(bb, x + 12, ry + 4, 130, rh - 8, c, 14)
            K.drawText(bb, it.dir == "lent" and "LENT" or "BORROWED", 22, x + 12, ry + 4, 130, rh - 8, K.WHITE, true)
            K.drawTextL(bb, (it.dir == "lent" and "to " or "from ") .. it.who .. ": " .. it.what, 26, x + 156, ry + 12, K.BLACK, true)
            K.drawTextL(bb, "since " .. it.d .. " · " .. age .. " days", 20, x + 156, ry + rh - 40, age > 60 and K.C.red or K.DARK)
        end
    end
    local function tap(tx, ty)
        local open = {}
        for _, it in ipairs(items) do if not it.back then open[#open + 1] = it end end
        local rh = math.floor((G.bh - 80) / PER)
        local it = open[(page - 1) * PER + math.floor((ty - 46) / rh) + 1]
        if not it then return end
        K.choose(it.who .. ": " .. it.what, { "✓ Returned / paid back", "Delete" }, function(j)
            if j == 1 then it.back = K.today() else for i, q in ipairs(items) do if q == it then table.remove(items, i) end end end
            save(); G.redraw()
        end)
    end
    local function add(dir)
        K.form(dir == "lent" and "I lent…" or "I borrowed…", { { dir == "lent" and "To whom" or "From whom", "" }, { "What (item or note)", "" }, { "Amount (if money)", "", num = true } }, function(v)
            if v[1] == "" then return end
            items[#items + 1] = { dir = dir, who = v[1], what = v[2] ~= "" and v[2] or (tonumber(v[3]) and K.fmt(tonumber(v[3]), 2) or "something"), amt = tonumber(v[3]), d = K.today() }
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Lent & Borrowed", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "I lent…", callback = function() add("lent") end }, { text = "I borrowed…", callback = function() add("borrowed") end },
          { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() page = page + 1; G.redraw() end } } } }
    G.set("Tap an entry when it comes back"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lending", is_doc_only = false }
