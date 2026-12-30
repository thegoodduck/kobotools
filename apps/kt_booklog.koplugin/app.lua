-- kobotools: book log (to-read / reading / finished, ratings, notes, yearly finished stats)
-- State lives in KT.dataDir("booklog")/state.lua.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

-- ENGINE START
local function validDate(s)
    local y, m, d = (s or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y then return false end
    local t = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
    return os.date("%Y-%m-%d", t) == s
end
-- Moving a finished book to another status used to throw its finish date away, so a mis-tap on
-- "Reading" and back on "Finished" re-dated the book to today (and moved it to this year's stats).
-- The date is kept aside and comes back.
local function setStatus(b, st, today)
    if st == b.status then return end
    if st == "finished" then
        if not b.finished or b.finished == "" then b.finished = b.finished_was or today end
        b.finished_was = nil
    elseif b.status == "finished" then
        b.finished_was = b.finished
        b.finished = nil
    end
    b.status = st
end
-- finished books of one year: count, per-month counts, average rating (nil if none), top-rated book
local function yearStats(books, year)
    local per_month, n, rsum, rn, best = {}, 0, 0, 0, nil
    for i = 1, 12 do per_month[i] = 0 end
    for _, b in ipairs(books) do
        if b.status == "finished" and type(b.finished) == "string" and tonumber(b.finished:sub(1, 4)) == year then
            n = n + 1
            local mo = tonumber(b.finished:sub(6, 7))
            if mo and mo >= 1 and mo <= 12 then per_month[mo] = per_month[mo] + 1 end
            if (b.rating or 0) > 0 then
                rsum = rsum + b.rating; rn = rn + 1
                if not best or b.rating > best.rating then best = b end
            end
        end
    end
    return n, per_month, rn > 0 and rsum / rn or nil, best
end
-- ENGINE END

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Blitbuffer = require("ffi/blitbuffer")
    local ButtonDialog = require("ui/widget/buttondialog")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local Geom = require("ui/geometry")
    local UIManager = require("ui/uimanager")
    local Widget = require("ui/widget/widget")

    local settings = UI.settings(KT, "booklog")
    local books = settings:readSetting("books")
    if type(books) ~= "table" then books = {} end
    local filter = settings:readSetting("filter") or "all"

    local STAR, STAR0 = "\u{2605}", "\u{2606}"
    local STATUS_NAME = { toread = "To read", reading = "Reading", finished = "Finished" }
    local FILTERS = { "all", "toread", "reading", "finished" }
    local FILTER_NAME = { all = "All", toread = "To read", reading = "Reading", finished = "Done" }

    local view = "list" -- "list" | "detail" | "stats"
    local page = 1
    local cur -- book shown in detail view
    local year = tonumber(os.date("%Y"))
    local app

    local function save()
        settings:saveSetting("books", books)
        settings:saveSetting("filter", filter)
        settings:flush()
    end

    ---------------------------------------------------------------- helpers
    local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
    local function today() return os.date("%Y-%m-%d") end
    local function stars(n)
        n = n or 0
        if n <= 0 then return "" end
        return STAR:rep(n) .. STAR0:rep(5 - n)
    end
    local function count(status)
        local n = 0
        for _, b in ipairs(books) do
            if status == "all" or b.status == status then n = n + 1 end
        end
        return n
    end

    local ORDER = { reading = 1, toread = 2, finished = 3 }
    local function visible()
        local out = {}
        for i, b in ipairs(books) do
            if filter == "all" or b.status == filter then out[#out + 1] = { b = b, i = i } end
        end
        table.sort(out, function(x, y)
            local ox, oy = ORDER[x.b.status] or 9, ORDER[y.b.status] or 9
            if filter == "all" and ox ~= oy then return ox < oy end
            if x.b.status == "finished" and y.b.status == "finished" and x.b.finished ~= y.b.finished then
                return (x.b.finished or "") > (y.b.finished or "")
            end
            return x.i < y.i
        end)
        return out
    end

    local function remove(b)
        for i, x in ipairs(books) do
            if x == b then table.remove(books, i) return end
        end
    end

    ---------------------------------------------------------------- actions
    local function statusSheet(title, cb)
        local d
        local function row(st, label)
            return {{ text = label, callback = function() UIManager:close(d); cb(st) end }}
        end
        d = ButtonDialog:new{ title = title, title_align = "center", buttons = {
            row("toread", "To read"), row("reading", "Reading now"), row("finished", "Finished"),
            {{ text = "Cancel", callback = function() UIManager:close(d) end }},
        } }
        UIManager:show(d)
    end

    local function addBook()
        UI.input{ title = "Book title", hint = "Title", ok = "Next", cb = function(t)
            t = trim(t)
            if t == "" then return end
            UI.input{ title = "Author", hint = "Author (optional)", ok = "Next", cb = function(a)
                statusSheet("Status of \"" .. t .. "\"", function(st)
                    local b = { title = t, author = trim(a), status = "toread", rating = 0, notes = "" }
                    setStatus(b, st, today())
                    table.insert(books, b)
                    if filter ~= "all" and filter ~= st then filter = st end
                    page = 1; save(); app:rebuild()
                end)
            end }
        end }
    end

    local function openBook(b) cur = b; view = "detail"; app:rebuild() end

    local function editText(field, label, multiline)
        UI.input{ title = label, text = cur[field] or "", multiline = multiline, cb = function(t)
            t = trim(t)
            if field == "title" and t == "" then return end
            cur[field] = t; save(); app:rebuild()
        end }
    end

    local function changeDate()
        UI.input{ title = "Finished (YYYY-MM-DD)", text = cur.finished or today(), cb = function(t)
            t = trim(t)
            if not validDate(t) then UI.info("Use the form YYYY-MM-DD.", 2) return end
            cur.finished = t
            if cur.status ~= "finished" then cur.status = "finished" end
            cur.finished_was = nil
            save(); app:rebuild()
        end }
    end

    ---------------------------------------------------------------- widgets
    local function right(widget, w, h)
        return RightContainer:new{ dimen = Geom:new{ w = w, h = h }, widget }
    end

    -- column chart of books finished per month (drawn with blitbuffer rects)
    local function monthChart(w, h, counts)
        local c = Widget:new{ dimen = Geom:new{ w = w, h = h } }
        function c:getSize() return Geom:new{ w = w, h = h } end
        local peak = 1
        for i = 1, 12 do if counts[i] > peak then peak = counts[i] end end
        function c:paintTo(bb, x, y)
            self.dimen.x, self.dimen.y = x, y
            local cw = math.floor(w / 12)
            bb:paintRect(x, y + h - 3, w, 3, Blitbuffer.COLOR_BLACK) -- baseline
            for i = 1, 12 do
                local bh = math.floor((h - 8) * counts[i] / peak + 0.5)
                if counts[i] > 0 then bh = math.max(bh, 6) end
                if bh > 0 then
                    bb:paintRect(x + (i - 1) * cw + 8, y + h - 3 - bh, cw - 16, bh, Blitbuffer.COLOR_BLACK)
                end
            end
        end
        return c
    end

    ---------------------------------------------------------------- views
    local function buildList(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m

        local aw = math.floor(inner * 0.42)
        local toolbar = UI.hrow({
            UI.btn{ text = "+ Add book", w = aw, h = 96, size = 32, dark = true, cb = addBook },
            UI.btn{ text = "Stats", w = inner - aw - 12, h = 96, size = 30,
                cb = function() view = "stats"; app:rebuild() end },
        }, 12)

        local fw = math.floor((inner - 3 * 8) / 4)
        local tabs = {}
        for _, f in ipairs(FILTERS) do
            tabs[#tabs + 1] = UI.btn{ text = FILTER_NAME[f] .. " " .. count(f), w = fw, h = 90, size = 24,
                dark = filter == f, cb = function() filter = f; page = 1; save(); app:rebuild() end }
        end
        local filters = UI.hrow(tabs, 8)

        local data = visible()
        local row_h = 150
        local chrome = 12 + 96 + 12 + 90 + 12 + 12 + 90 + 30
        local per = math.max(1, math.floor((bh - chrome) / row_h))
        local pages = math.max(1, math.ceil(#data / per))
        if page > pages then page = pages end
        local rows = {}
        local side_w = 250
        local mid_w = inner - 30 - side_w
        for i = (page - 1) * per + 1, math.min(#data, page * per) do
            local b = data[i].b
            local sub = b.author ~= "" and b.author or "unknown author"
            local tag, tag2
            if b.status == "finished" then
                tag = b.finished or ""
                tag2 = stars(b.rating)
            else
                tag = STATUS_NAME[b.status]
                tag2 = ""
            end
            local mid = UI.vcol({
                UI.text(b.title, 28, { bold = true, max_width = mid_w - 10 }),
                UI.text(sub, 22, { fg = UI.GRAY, max_width = mid_w - 10 }),
            }, 0)
            local side = UI.vcol({
                right(UI.text(tag, 22, { fg = b.status == "reading" and UI.BLACK or UI.GRAY, bold = b.status == "reading",
                    max_width = side_w - 10 }), side_w - 10, 50),
                right(UI.text(tag2 ~= "" and tag2 or " ", 22, { max_width = side_w - 10 }), side_w - 10, 50),
            }, 0)
            rows[#rows + 1] = UI.vcol({
                UI.tappable(UI.hrow({ UI.fixed(mid, mid_w, 128), side }, 0), inner, row_h - 6,
                    function() openBook(b) end, function() openBook(b) end),
                UI.hline(inner, Blitbuffer.COLOR_LIGHT_GRAY),
            }, 0)
        end
        if #data == 0 then
            rows[#rows + 1] = UI.vspace(60)
            rows[#rows + 1] = UI.para(filter == "all" and "No books yet. Tap \"+ Add book\"."
                or "No books with this status.", 30, inner, { fg = UI.GRAY })
        end
        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 6)
        local foot = UI.pager(inner, 90, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(12), toolbar, UI.vspace(12), filters, UI.vspace(12), area, UI.vspace(12), foot }, 0) }
    end

    local function buildDetail(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local b = cur
        local third = math.floor((inner - 24) / 3)

        local top = UI.hrow({
            UI.btn{ text = "< Back", w = math.floor(inner * 0.3), h = 90, size = 28,
                cb = function() view = "list"; app:rebuild() end },
        }, 0)

        local seg = {}
        for _, st in ipairs({ "toread", "reading", "finished" }) do
            seg[#seg + 1] = UI.btn{ text = STATUS_NAME[st], w = third, h = 90, size = 26, dark = b.status == st,
                cb = function() setStatus(b, st, today()); save(); app:rebuild() end }
        end

        local sw = math.floor((inner - 4 * 8) / 5)
        local rate = {}
        for n = 1, 5 do
            rate[#rate + 1] = UI.btn{ text = n <= (b.rating or 0) and STAR or STAR0, w = sw, h = 90, size = 40,
                cb = function()
                    b.rating = (b.rating == n) and 0 or n
                    save(); app:rebuild()
                end }
        end

        local fin
        if b.status == "finished" then
            fin = UI.hrow({
                UI.fixed(UI.text("Finished " .. (b.finished or "?"), 28, { max_width = inner - 260 }), inner - 260, 90),
                UI.btn{ text = "Change date", w = 248, h = 90, size = 24, cb = changeDate },
            }, 0)
        else
            fin = UI.text(" ", 28)
        end

        local notes = (b.notes and b.notes ~= "") and b.notes or "No notes yet."
        local ew = math.floor((inner - 3 * 10) / 4)
        local edits = UI.hrow({
            UI.btn{ text = "Title", w = ew, h = 90, size = 26, cb = function() editText("title", "Title") end },
            UI.btn{ text = "Author", w = ew, h = 90, size = 26, cb = function() editText("author", "Author") end },
            UI.btn{ text = "Notes", w = ew, h = 90, size = 26, cb = function() editText("notes", "Notes", true) end },
            UI.btn{ text = "Delete", w = ew, h = 90, size = 26, cb = function()
                UI.confirm("Delete \"" .. b.title .. "\"?", "Delete", function()
                    remove(b); view = "list"; save(); app:rebuild()
                end)
            end },
        }, 10)

        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({
                UI.vspace(12), top, UI.vspace(16),
                UI.para(b.title, 38, inner, { bold = true }),
                UI.vspace(4),
                UI.text(b.author ~= "" and ("by " .. b.author) or "unknown author", 28, { fg = UI.GRAY, max_width = inner }),
                UI.vspace(18),
                UI.hrow(seg, 12), UI.vspace(12),
                UI.hrow(rate, 8), UI.vspace(12),
                fin, UI.vspace(6),
                UI.hline(inner), UI.vspace(10),
                UI.text("Notes", 24, { fg = UI.GRAY }),
                UI.fixed(UI.para(notes, 28, inner, { height = 300, fg = (b.notes and b.notes ~= "") and UI.BLACK or UI.GRAY }), inner, 310),
                UI.vspace(10),
                edits,
            }, 0) }
    end

    local function buildStats(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local n, per_month, avgr, best = yearStats(books, year)
        local navw = 130
        local nav = UI.hrow({
            UI.btn{ text = "<", w = navw, h = 90, size = 34, cb = function() year = year - 1; app:rebuild() end },
            CenterContainer:new{ dimen = Geom:new{ w = inner - 2 * navw, h = 90 }, UI.text(tostring(year), 40, { bold = true }) },
            UI.btn{ text = ">", w = navw, h = 90, size = 34, cb = function() year = year + 1; app:rebuild() end },
        }, 0)
        local avg = avgr and string.format("%.1f", avgr) or "-"
        local function stat(big, small)
            return UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = math.floor(inner / 2), h = 190 }, UI.vcol({
                UI.text(big, 56, { bold = true }), UI.text(small, 24, { fg = UI.GRAY }) }, 0, "center") },
                math.floor(inner / 2), 190)
        end
        local cw = math.floor(inner / 12)
        local nums, labels = {}, {}
        local L = { "J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D" }
        for i = 1, 12 do
            nums[#nums + 1] = CenterContainer:new{ dimen = Geom:new{ w = cw, h = 50 },
                UI.text(per_month[i] > 0 and tostring(per_month[i]) or "", 24, { bold = true }) }
            labels[#labels + 1] = CenterContainer:new{ dimen = Geom:new{ w = cw, h = 50 }, UI.text(L[i], 24, { fg = UI.GRAY }) }
        end
        local best_line = best and ("Top rated: " .. best.title .. "  " .. stars(best.rating)) or "Rate finished books to see your favourite."
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({
                UI.vspace(12),
                UI.btn{ text = "< Back", w = math.floor(inner * 0.3), h = 90, size = 28,
                    cb = function() view = "list"; app:rebuild() end },
                UI.vspace(12), nav, UI.vspace(20),
                UI.hrow({ stat(tostring(n), n == 1 and "book finished" or "books finished"),
                          stat(avg, "average rating") }, 0),
                UI.vspace(10),
                UI.para(best_line, 26, inner, { fg = UI.GRAY, height = 110 }),
                UI.vspace(20),
                UI.text("Finished per month", 26, { bold = true }),
                UI.vspace(6),
                UI.hrow(nums, 0),
                monthChart(cw * 12, 300, per_month),
                UI.hrow(labels, 0),
                UI.vspace(20), UI.hline(inner), UI.vspace(10),
                UI.text("All time:  " .. count("finished") .. " finished  \u{00B7}  " .. count("reading") .. " reading  \u{00B7}  "
                    .. count("toread") .. " to read", 26, { max_width = inner }),
            }, 0) }
    end

    app = UI.app{
        title = "Book Log",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            a.title = "Book Log"
            if view == "detail" and cur then return buildDetail(bw, bh) end
            if view == "stats" then return buildStats(bw, bh) end
            view = "list"
            return buildList(bw, bh)
        end,
        on_swipe = function(dir)
            if view ~= "list" then return end
            if dir == "west" then page = page + 1; app:rebuild()
            elseif dir == "east" and page > 1 then page = page - 1; app:rebuild() end
        end,
    }
end
