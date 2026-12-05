-- Baby Names: Shortlist names together: each partner rates them, and the list ranks your shared favourites
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.babynames = function(on_close)
    local K = require("ktkit")
    local st = K.settings("babynames")
    local s = st:readSetting("s") or { a = "Partner A", b = "Partner B", names = { { n = "Olivia", ra = 4, rb = 5 }, { n = "Leo", ra = 5, rb = 3 }, { n = "Maya", ra = 3, rb = 4 } } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function score(e) return (e.ra or 0) + (e.rb or 0) - math.abs((e.ra or 0) - (e.rb or 0)) * 0.3 end
    local SW = 46                     -- one star's width = its tap target
    local page = 1
    local function geo(w, h)
        local rh = math.floor(math.max(84, math.min(110, (h - 60) / math.max(1, #s.names))))
        local per = math.max(1, math.floor((h - 50) / rh))
        local pages = math.max(1, math.ceil(#s.names / per))
        if page > pages then page = pages end
        return rh, per, pages, w - 10 * SW - 50, w - 5 * SW - 20   -- row height, rows per page, pages, x of A stars, x of B stars
    end
    local function paint(bb, x, y, w, h)
        table.sort(s.names, function(p, q) return score(p) > score(q) end)
        local rh, per, pages, ax, bx = geo(w, h)
        K.drawText(bb, s.a, 24, x + ax, y + 6, 5 * SW, 34, K.C.blue, true)
        K.drawText(bb, s.b, 24, x + bx, y + 6, 5 * SW, 34, K.C.pink, true)
        if pages > 1 then K.drawTextL(bb, "page " .. page .. "/" .. pages, 24, x + 24, y + 8, K.DARK) end
        for row = 1, per do
            local i = (page - 1) * per + row
            local e = s.names[i]
            if not e then break end
            local ry = y + 44 + (row - 1) * rh
            if i <= 3 then K.rrect(bb, x + 12, ry + 4, w - 24, rh - 8, ({ K.C.lyellow, K.rgb(0xEE, 0xEE, 0xF4), K.C.lorange })[i], 12) end
            K.drawTextL(bb, i .. ". " .. e.n, 32, x + 30, ry + math.floor(rh / 2) - 22, K.BLACK, true)
            for k = 1, 5 do
                K.drawText(bb, "★", 38, x + ax + (k - 1) * SW, ry, SW, rh, k <= (e.ra or 0) and K.C.blue or K.LIGHT, true)
                K.drawText(bb, "★", 38, x + bx + (k - 1) * SW, ry, SW, rh, k <= (e.rb or 0) and K.C.pink or K.LIGHT, true)
            end
        end
        if #s.names == 0 then K.drawText(bb, "No names yet — tap  ＋ Name", 30, x, y + 120, w, 60, K.GRAY) end
    end
    local function tap(tx, ty)
        local rh, per, _, ax, bx = geo(G.bw, G.bh)
        local row = math.floor((ty - 44) / rh) + 1
        if ty < 44 or row > per then return end
        local i = (page - 1) * per + row
        local e = s.names[i]
        if not e then return end
        -- tapping the star that's already the rating clears it back to 0
        local function rate(old, x0) local v = K.clamp(math.floor((tx - x0) / SW) + 1, 1, 5); return v == old and 0 or v end
        if tx >= ax and tx < ax + 5 * SW then e.ra = rate(e.ra, ax)
        elseif tx >= bx and tx < bx + 5 * SW then e.rb = rate(e.rb, bx)
        elseif tx < ax - 10 then K.confirm("Remove " .. e.n .. "?", function() table.remove(s.names, i); save(); G.redraw() end, "Remove") return
        else return end
        save(); G.redraw()
    end
    G = K.game{ title = "Baby Names", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Name", callback = function() K.input("Add names (comma separated)", "", function(t) for n in t:gmatch("[^,]+") do n = n:gsub("^%s+", ""):gsub("%s+$", ""); if n ~= "" then s.names[#s.names + 1] = { n = n, ra = 0, rb = 0 } end end save(); G.redraw() end) end },
          { text = "Partners…", callback = function() K.form("Who's rating?", { { "First partner", s.a }, { "Second partner", s.b } }, function(v) s.a, s.b = v[1], v[2]; save(); G.redraw() end) end },
          { text = "Page ▶", callback = function() local _, _, pages = geo(G.bw, G.bh); page = page % pages + 1; G.redraw() end },
          { text = "Help", callback = function() K.viewer("Baby Names", "Tap the stars in each partner's column to rate a name 1–5 (tap the same star again to clear it). Names you both love rise to the top; big disagreements count against a name. Tap a name itself to remove it.") end } } } }
    G.set("Tap stars to rate · shared favourites rise to the top"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_babynames", is_doc_only = false }
