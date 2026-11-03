-- Baby Names: Shortlist names together: each partner rates them, and the list ranks your shared favourites
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.babynames = function(on_close)
    local K = require("ktkit")
    local st = K.settings("babynames")
    local s = st:readSetting("s") or { a = "Partner A", b = "Partner B", names = { { n = "Olivia", ra = 4, rb = 5 }, { n = "Leo", ra = 5, rb = 3 }, { n = "Maya", ra = 3, rb = 4 } } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function score(e) return (e.ra or 0) + (e.rb or 0) - math.abs((e.ra or 0) - (e.rb or 0)) * 0.3 end
    local function paint(bb, x, y, w, h)
        table.sort(s.names, function(p, q) return score(p) > score(q) end)
        K.drawTextL(bb, s.a, 22, x + w - 330, y + 8, K.C.blue, true)
        K.drawTextL(bb, s.b, 22, x + w - 170, y + 8, K.C.pink, true)
        local rh = math.floor(math.min(90, (h - 60) / math.max(1, #s.names)))
        for i, e in ipairs(s.names) do
            local ry = y + 44 + (i - 1) * rh
            if ry + rh > y + h then break end
            if i <= 3 then K.rrect(bb, x + 12, ry + 4, w - 24, rh - 8, ({ K.C.lyellow, K.rgb(0xEE, 0xEE, 0xF4), K.C.lorange })[i], 12) end
            K.drawTextL(bb, i .. ". " .. e.n, 30, x + 24, ry + rh / 2 - 20, K.BLACK, true)
            for k = 1, 5 do
                K.drawTextL(bb, "★", 26, x + w - 330 + (k - 1) * 28, ry + rh / 2 - 18, k <= (e.ra or 0) and K.C.blue or K.LIGHT, true)
                K.drawTextL(bb, "★", 26, x + w - 170 + (k - 1) * 28, ry + rh / 2 - 18, k <= (e.rb or 0) and K.C.pink or K.LIGHT, true)
            end
        end
    end
    local function tap(tx, ty)
        local rh = math.floor(math.min(90, (G.bh - 60) / math.max(1, #s.names)))
        local i = math.floor((ty - 44) / rh) + 1
        local e = s.names[i]
        if not e then return end
        if tx >= G.bw - 330 and tx < G.bw - 190 then e.ra = K.clamp(math.floor((tx - (G.bw - 330)) / 28) + 1, 1, 5)
        elseif tx >= G.bw - 170 then e.rb = K.clamp(math.floor((tx - (G.bw - 170)) / 28) + 1, 1, 5)
        else K.confirm("Remove " .. e.n .. "?", function() table.remove(s.names, i); save(); G.redraw() end, "Remove") return end
        save(); G.redraw()
    end
    G = K.game{ title = "Baby Names", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Name", callback = function() K.input("Add names (comma separated)", "", function(t) for n in t:gmatch("[^,]+") do n = n:gsub("^%s+", ""):gsub("%s+$", ""); if n ~= "" then s.names[#s.names + 1] = { n = n, ra = 0, rb = 0 } end end save(); G.redraw() end) end },
          { text = "Partners…", callback = function() K.form("Who's rating?", { { "First partner", s.a }, { "Second partner", s.b } }, function(v) s.a, s.b = v[1], v[2]; save(); G.redraw() end) end },
          { text = "Help", callback = function() K.viewer("Baby Names", "Tap the stars in each partner's column to rate a name 1–5. Names you both love rise to the top; big disagreements count against a name. Tap a name itself to remove it.") end } } } }
    G.set("Tap stars to rate · shared favourites rise to the top"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_babynames", is_doc_only = false }
