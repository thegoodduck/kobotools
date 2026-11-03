-- Wikipedia Top Reads: The most-read Wikipedia articles yesterday, as a colour chart; tap one to read it
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wikitop = function(on_close)
    local K = require("ktkit")
    local G
    local rows, day
    local SKIP = { ["Main_Page"] = true, ["Special:Search"] = true, ["-"] = true, ["Wikipedia:Featured_pictures"] = true }
    local function load(offset)
        offset = offset or 1
        local dn = K.dayNum(K.today()) - offset
        day = os.date("%Y/%m/%d", dn * 86400 + 43200)
        K.work("Loading page views…", function() return K.getJSON("https://wikimedia.org/api/rest_v1/metrics/pageviews/top/en.wikipedia/all-access/" .. day, { ["User-Agent"] = "kobotools/2.0 (KOReader app)" }) end, function(d)
            local arts = d and d.items and d.items[1] and d.items[1].articles
            if not arts then if offset < 3 then load(offset + 1) else K.info("Page views not available yet.") end return end
            rows = {}
            for _, a in ipairs(arts) do
                if not SKIP[a.article] and not a.article:find("^Special:") and not a.article:find("^Wikipedia:") and not a.article:find("^Portal:") then rows[#rows + 1] = { a.article:gsub("_", " "), a.views, a.article } end
                if #rows >= 40 then break end
            end
            G.set("English Wikipedia · " .. day); G.redraw(true)
        end)
    end
    local page = 1
    local PER = 12
    local function paint(bb, x, y, w, h)
        if not rows then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local mx = rows[1] and rows[1][2] or 1
        local rh = math.floor((h - 40) / PER)
        for k = 1, PER do
            local i = (page - 1) * PER + k
            local r = rows[i]
            if not r then break end
            local ry = y + (k - 1) * rh
            local c = K.SEQ[(i - 1) % #K.SEQ + 1]
            local bw = math.floor((w - 40) * r[2] / mx)
            K.rrect(bb, x + 20, ry + 6, math.max(12, bw), rh - 12, K.LSEQ[(i - 1) % #K.LSEQ + 1] or K.LIGHT, 10)
            K.fill(bb, x + 20, ry + 6, 10, rh - 12, c)
            K.drawTextL(bb, i .. ". " .. r[1]:sub(1, 42), 24, x + 40, ry + rh / 2 - 16, K.BLACK, true)
            local v = K.fmt(r[2] / 1000, 0) .. "k"
            K.drawTextL(bb, v, 22, x + w - 30 - K.textWidth(v, 22), ry + rh / 2 - 14, c, true)
        end
        K.drawText(bb, "Page " .. page .. " / " .. math.ceil(#rows / PER) .. " · views in thousands", 20, x, y + h - 32, w, 28, K.DARK)
    end
    local function tap(tx, ty)
        if not rows then return end
        local rh = math.floor((G.bh - 40) / PER)
        local r = rows[(page - 1) * PER + math.floor(ty / rh) + 1]
        if r then K.web("https://en.m.wikipedia.org/wiki/" .. r[3]) end
    end
    G = K.game{ title = "Wikipedia Top Reads", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() if rows then page = math.min(math.ceil(#rows / PER), page + 1) end G.redraw() end },
          { text = "Day before", callback = function() local y, m, d = day:match("(%d+)/(%d+)/(%d+)"); local off = K.dayNum(K.today()) - K.dayNum(y .. "-" .. m .. "-" .. d) + 1; page = 1; load(off) end },
          { text = "Yesterday", callback = function() page = 1; load(1) end } } } }
    G.set("Loading…"); G.show()
    load(1)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wikitop", is_doc_only = false }
