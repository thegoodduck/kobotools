-- Reading Stats: Your KOReader reading statistics: time per day, top books and totals in colour charts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.readstats = function(on_close)
    local K = require("ktkit")
    local DataStorage = require("datastorage")
    local lfs = require("libs/libkoreader-lfs")
    local path = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
    local data = { days = {}, books = {}, total = 0, pages = 0, nbooks = 0 }
    local err
    local function load()
        if not lfs.attributes(path, "mode") then err = "No KOReader statistics yet.\nRead a book in KOReader with the Statistics plugin enabled."; return end
        local ok, e = pcall(function()
            local SQ3 = require("lua-ljsqlite3/init")
            local conn = SQ3.open(path)
            local n, t, p = conn:rowexec("SELECT count(*), sum(total_read_time), sum(total_read_pages) FROM book")
            data.nbooks, data.total, data.pages = tonumber(n) or 0, tonumber(t) or 0, tonumber(p) or 0
            local since = os.time() - 14 * 86400
            local r = conn:exec(string.format("SELECT date(start_time, 'unixepoch', 'localtime') AS d, sum(duration) AS s, count(*) AS c FROM page_stat_data WHERE start_time > %d GROUP BY d ORDER BY d", since))
            local byDay = {}
            if r then for i = 1, #r[1] do byDay[r[1][i]] = { tonumber(r[2][i]) or 0, tonumber(r[3][i]) or 0 } end end
            for k = 13, 0, -1 do local d = K.ymd(K.dayNum(K.today()) - k); data.days[#data.days + 1] = { d:sub(9, 10), (byDay[d] and byDay[d][1] or 0) / 60, byDay[d] and byDay[d][2] or 0 } end
            local b = conn:exec("SELECT title, authors, total_read_time, total_read_pages, pages FROM book ORDER BY total_read_time DESC LIMIT 12")
            if b then for i = 1, #b[1] do data.books[#data.books + 1] = { title = b[1][i], author = b[2][i], time = tonumber(b[3][i]) or 0, read = tonumber(b[4][i]) or 0, pages = tonumber(b[5][i]) or 0 } end end
            conn:close()
        end)
        if not ok then err = "Could not read statistics: " .. tostring(e) end
    end
    load()
    local function hm(s) return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s / 60) % 60) end
    local G
    local function paint(bb, x, y, w, h)
        if err then K.drawWrapped(bb, err, 34, x + 20, y + 40, w - 40, K.DARK) return end
        local tiles = { { "Books", tostring(data.nbooks), K.C.blue }, { "Time read", hm(data.total), K.C.green }, { "Pages", tostring(data.pages), K.C.orange } }
        local tw = math.floor(w / 3)
        for i, t in ipairs(tiles) do
            K.rbox(bb, x + (i - 1) * tw + 6, y, tw - 12, 150, t[3], false, 0, 20)
            K.drawText(bb, t[2], 46, x + (i - 1) * tw, y + 10, tw, 80, K.WHITE, true)
            K.drawText(bb, t[1], 26, x + (i - 1) * tw, y + 90, tw, 50, K.WHITE)
        end
        K.drawTextL(bb, "Minutes read per day (last 14 days)", 26, x, y + 170, K.BLACK, true)
        K.bars(bb, x, y + 210, w, math.floor(h * 0.35), data.days, { K.C.teal }, function(v) return tostring(math.floor(v)) end)
        local ly = y + 230 + math.floor(h * 0.35)
        K.drawTextL(bb, "Most-read books", 26, x, ly, K.BLACK, true)
        for i, b in ipairs(data.books) do
            local yy = ly + 10 + i * 46
            if yy > y + h - 40 then break end
            local pct = b.pages > 0 and math.min(1, b.read / b.pages) or 0
            K.fill(bb, x, yy + 34, math.floor(w * pct), 6, K.SEQ[(i - 1) % #K.SEQ + 1])
            K.drawTextL(bb, (b.title or "?"):sub(1, 40), 26, x, yy, K.BLACK)
            K.drawTextL(bb, hm(b.time), 24, x + w - 160, yy, K.DARK)
        end
    end
    G = K.game{ title = "Reading Stats", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Refresh", callback = function() data = { days = {}, books = {}, total = 0, pages = 0, nbooks = 0 }; err = nil; load(); G.redraw(true) end },
          { text = "Book list", callback = function()
            local t = {} for i, b in ipairs(data.books) do t[i] = string.format("%s\n  %s — %s, %d/%d pages", b.title or "?", b.author or "", hm(b.time), b.read, b.pages) end
            K.viewer("Books", #t > 0 and table.concat(t, "\n\n") or "No books yet") end } } } }
    G.set("From KOReader's statistics plugin"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_readstats", is_doc_only = false }
