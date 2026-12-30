-- Kit tests: damaged saved files must not crash ktduel, K.game's keep, K.records or K.calcApp, and good
-- saves must come back unchanged; K.num, number fields, K.work/K.busy, and day numbers under six time zones.
-- Run from the repo root: luajit apps/kt_kit.koplugin/test.lua
--   KT_KIT_ALL=1   all duel, record and calculator apps (slow), not a sample of them
--   KT_KIT_TAPS=n  random taps before the files are damaged (default 300)
-- It runs ktmock (tools/ktmock/ktmock.lua) for each app. With KT_MOCK_SCRIPT set to this file, ktmock
-- runs the kit unit checks below inside its KOReader stand-in (the "inside ktmock" part).
local ui = ...
local unpack = table.unpack or unpack

local function deepEq(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b or (a ~= a and b ~= b) end
    for k, v in pairs(a) do if not deepEq(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function copy(t)
    if type(t) ~= "table" then return t end
    local o = {} for k, v in pairs(t) do o[k] = copy(v) end return o
end

-- ======================================================================= inside ktmock
if type(ui) == "table" and ui.check then
    local K = require("ktkit")
    local D = require("ktduel")
    local check = ui.check
    local step = os.getenv("KT_KIT_STEP") or "unit"
    if step == "addrecords" then -- add three entries with the form's defaults
        for _ = 1, 3 do -- the list's own first row (an app may add rows like "＋ Add common tasks" below it)
            local lab
            for _, l in ipairs(ui.labels()) do if l:find("＋ Add", 1, true) then lab = l break end end
            ui.press("^" .. (lab or "＋ Add"):gsub("%p", "%%%0") .. "$"); ui.press("Save$")
        end
        return
    end
    if step == "none" then return end
    if step == "comma" then -- number fields typed with a decimal comma; then an unreadable one is refused
        local function addRow()
            for _, l in ipairs(ui.labels()) do if l:find("＋ Add", 1, true) then return "^" .. l:gsub("%p", "%%%0") .. "$" end end
            return "＋ Add"
        end
        local function form() local top = ui.shown[#ui.shown] return top and top.fields and top end
        ui.press(addRow())
        local f, nums = form(), 0
        for _, fd in ipairs(f and f.fields or {}) do if fd.input_type == "number" then fd.text = "12,50"; nums = nums + 1 end end
        ui.press("Save$")
        print("comma: " .. nums .. " number fields")
        if nums == 0 then return end
        ui.press(addRow())
        f = form()
        for _, fd in ipairs(f and f.fields or {}) do if fd.input_type == "number" then fd.text = "12,5,0" end end
        ui.press("Save$")
        local top = ui.shown[#ui.shown]
        check(top and top.__name == "InfoMessage" and tostring(top.text):find("must be a number", 1, true), "comma: an unreadable number gets a message")
        if top and top.__name == "InfoMessage" then require("ui/uimanager"):close(top) end
        check(form() ~= nil, "comma: the form is back")
        if form() then ui.press("Cancel") end
        return
    end
    if step == "dates" then -- day numbers under the time zone in TZ
        local tz = os.getenv("TZ") or "(local)"
        local n0, n1 = K.dayNum("1990-01-01"), K.dayNum("2040-12-31")
        check(n0 == 7305 and n1 == 25932, tz .. ": 1990-01-01 and 2040-12-31 are days 7305 and 25932 (" .. tostring(n0) .. ", " .. tostring(n1) .. ")")
        local bad, prev = 0, nil
        for n = n0, n1 do
            local s = K.ymd(n)
            local ok = K.dayNum(s) == n and s == os.date("!%Y-%m-%d", n * 86400) -- round trip; the calendar date of day n
                and os.date("%Y-%m-%d", K.dayTime(n)) == s -- local os.date agrees: noon of day n is on day n
                and K.dayDate("%Y-%m-%d", n) == s and (prev == nil or s > prev)
            if not ok then
                bad = bad + 1
                if bad <= 3 then check(false, tz .. ": day " .. n .. " = " .. s .. " (back " .. tostring(K.dayNum(s)) .. ", local noon " .. os.date("%Y-%m-%d %H:%M", K.dayTime(n)) .. ")") end
            end
            prev = s
        end
        check(bad == 0, tz .. ": every day 1990-2040 round-trips and agrees with os.date (" .. bad .. " wrong)")
        -- walk local time in 5-hour steps (every hour of the day, both sides of each DST change): the local
        -- date's day number never skips or goes back
        local t, last, jumps = os.time{ year = 1990, month = 1, day = 1, hour = 0 }, nil, 0
        local stop = os.time{ year = 2040, month = 12, day = 31, hour = 23 }
        while t <= stop do
            local dn = K.dayNum(os.date("%Y-%m-%d", t))
            if last and dn ~= last and dn ~= last + 1 then jumps = jumps + 1 end
            last, t = dn, t + 5 * 3600
        end
        check(jumps == 0, tz .. ": the local date's day number steps by 0 or 1 every 5 hours (" .. jumps .. " jumps)")
        check(K.dayNum(K.today()) == K.dayNum(os.date("%Y-%m-%d")) and K.ymd(K.dayNum(K.today())) == K.today(), tz .. ": today round-trips")
        check(K.dayNum("2026-02-30") == K.dayNum("2026-03-02") and K.dayNum("2026-13-01") == K.dayNum("2027-01-01")
            and K.dayNum("2026-03-00") == K.dayNum("2026-02-28") and K.dayNum("2024-1-5") == K.dayNum("2024-01-05"), tz .. ": run-over dates count on like os.time")
        check(K.dayNum("x") == nil and K.dayNum(nil) == nil and K.dayNum("2026/01/02") == nil, tz .. ": not a date -> nil")
        check(K.ymd(0) == "1970-01-01" and K.ymd(-1) == "1969-12-31" and K.ymd(11016) == "2000-02-29" and K.ymd(K.dayNum("2100-03-01") - 1) == "2100-02-28",
            tz .. ": epoch, before it, leap days")
        check(K.dayDate("%w %a", K.dayNum("2026-12-30")) == "3 Wed", tz .. ": dayDate weekday")
        -- apps that draw day n with os.date(fmt, n * 86400 + 43200) in local time get the next day east of UTC+12
        local off = 0
        for n = n0, n1, 7 do if os.date("%Y-%m-%d", n * 86400 + 43200) ~= K.ymd(n) then off = off + 1 end end
        if off > 0 then print("NOTE " .. tz .. ": os.date(fmt, n * 86400 + 43200) shows another day for " .. off .. " of " .. math.floor((n1 - n0) / 7) + 1 .. " sampled days; use K.dayDate") end
        print("kit date checks done " .. tz)
        return
    end

    -- K.num ----------------------------------------------------------------------
    local numCases = {
        { "12.50", 12.5 }, { "12,50", 12.5 }, { " 12,5 ", 12.5 }, { "1 234,50", 1234.5 }, { "1,234.50", 1234.5 },
        { "1.234,50", 1234.5 }, { "1,234,567", 1234567 }, { "1.234.567", 1234567 }, { "1\194\160234,50", 1234.5 },
        { "1\226\128\175234,5", 1234.5 }, { "1'234.5", 1234.5 }, { "-3", -3 }, { "\226\136\1463,5", -3.5 }, { "+7", 7 },
        { "$12.50", 12.5 }, { "12,50 $", 12.5 }, { "-$4", -4 }, { "€ 3,20", 3.2 }, { "1e3", 1000 }, { ",5", 0.5 }, { "5.", 5 },
        { "0", 0 }, { "007", 7 }, { "1,234", 1.234 }, { 42, 42 }, { "1 234 567,89", 1234567.89 },
        { "", nil }, { "  ", nil }, { "abc", nil }, { "12abc", nil }, { "1,2,3", nil }, { "12.5.6", nil }, { "1,23.4", nil },
        { "0x10", nil }, { "inf", nil }, { "nan", nil }, { "1e999", nil }, { "1 2", nil }, { ".", nil }, { ",", nil }, { "--3", nil },
        { "1,234,5", nil }, { "12,34,56.7", nil }, { "$", nil }, { {}, nil }, { true, nil }, { 0 / 0, nil }, { math.huge, nil }, { "12 $ 5", nil },
    }
    for _, c in ipairs(numCases) do
        local got = K.num(c[1])
        check(got == c[2] or (got and c[2] and math.abs(got - c[2]) < 1e-9), "K.num(" .. tostring(c[1]) .. ") = " .. tostring(got) .. ", want " .. tostring(c[2]))
    end

    -- K.records: numbers typed with a comma; unreadable ones refused -------------
    do
        local of = { { key = "what", label = "What", default = "" }, { key = "amount", label = "Amount", num = true, default = 0 },
            { key = "qty", label = "Qty", num = true } }
        local mr = K.records{ app = "kittest_num", title = "Num", fields = of, text = function(r) return r.what .. " " .. r.amount end }
        local function saved() return K.settings("kittest_num"):readSetting("records") or {} end
        local function form() local top = ui.shown[#ui.shown] return top and top.fields and top end
        ui.press("＋ Add")
        local f = form()
        check(f ~= nil, "records: the add form opens")
        if f then
            f.fields[1].text, f.fields[2].text, f.fields[3].text = "lunch", "12,50", ""
            ui.press("Save$")
            local r = saved()[1]
            check(r and r.amount == 12.5 and r.qty == 0, "records: \"12,50\" saved as 12.5, a blank number as 0 (" .. tostring(r and r.amount) .. ", " .. tostring(r and r.qty) .. ")")
        end
        ui.press("＋ Add")
        f = form()
        if f then
            f.fields[1].text, f.fields[2].text, f.fields[3].text = "rent", "1 234,50", "2"
            ui.press("Save$")
            local r = saved()[2]
            check(r and r.amount == 1234.5 and r.qty == 2, "records: \"1 234,50\" saved as 1234.5")
        end
        ui.press("＋ Add")
        f = form()
        if f then
            f.fields[1].text, f.fields[2].text, f.fields[3].text = "oops", "12,5,0", "3"
            ui.press("Save$")
            check(#saved() == 2, "records: an unreadable number saves nothing (" .. #saved() .. " entries)")
            local top = ui.shown[#ui.shown]
            check(top and top.__name == "InfoMessage" and tostring(top.text):find("Amount", 1, true) ~= nil, "records: a message names the field (" .. tostring(top and top.text) .. ")")
            if top and top.__name == "InfoMessage" then require("ui/uimanager"):close(top) end
            local f2 = form()
            check(f2 and f2 ~= f and f2.fields[1].text == "oops" and f2.fields[2].text == "12,5,0", "records: the form comes back with what was typed")
            if f2 then f2.fields[2].text = "12,05"; ui.press("Save$") end
            local r = saved()[3]
            check(#saved() == 3 and r and r.what == "oops" and r.amount == 12.05 and r.qty == 3, "records: fixed and saved after the message")
        end
        -- editing an entry: a bad number leaves the entry as it was
        ui.press("item lunch ")
        ui.press("Edit$")
        f = form()
        if f then
            f.fields[2].text = "twelve"
            ui.press("Save$")
            local top = ui.shown[#ui.shown]
            if top and top.__name == "InfoMessage" then require("ui/uimanager"):close(top) end
            check(saved()[1].amount == 12.5, "records: a bad edit leaves the entry unchanged")
            f = form()
            if f then ui.press("Cancel") end
        end
        -- a number field saved as text by another version is read with K.num
        local cl = K._cleanRecords({ fields = of, text = function(r) return r.what end }, { { what = "a", amount = "12,50", qty = "x" } })
        check(cl[1] and cl[1].amount == 12.5 and cl[1].qty == 0, "records: a saved \"12,50\" is read as 12.5")
        K.close(mr)
    end

    -- K.calcApp: comma decimals, unreadable input says so -------------------------
    do
        local got
        local mc = K.calcApp{ app = "kittest_calc", title = "Calc", inputs = { { key = "a", label = "Price", num = true, default = 2 } },
            compute = function(v) got = v.a return { { "Twice", K.fmt(v.a * 2) } } end }
        local function typeIn(t)
            ui.press("Price")
            local top = ui.shown[#ui.shown]
            if top and top.setInputText then top:setInputText(t) end
            ui.press("button OK$")
        end
        typeIn("3,25")
        check(got == 3.25, "calc: \"3,25\" is 3.25 (" .. tostring(got) .. ")")
        typeIn("abc")
        local top = ui.shown[#ui.shown]
        check(got == 3.25 and top and top.__name == "InfoMessage" and tostring(top.text):find("Price", 1, true), "calc: unreadable input keeps the value and says so")
        if top and top.__name == "InfoMessage" then require("ui/uimanager"):close(top) end
        typeIn("")
        top = ui.shown[#ui.shown]
        check(got == 3.25 and not (top and top.__name == "InfoMessage"), "calc: a blank keeps the value, no message")
        K.close(mc)
    end

    -- K.calcApp on a damaged inputs file: opens with the defaults, readable values kept
    do
        local ins = { { key = "a", label = "A", num = true, default = 2 }, { key = "b", label = "B", choices = { "x", "y" }, default = "x" } }
        for i, bad in ipairs({ { "x", 2, "x" }, { 5, 2, "x" }, { true, 2, "x" }, { { a = {}, b = { 1 } }, 2, "x" }, { { a = "3,5", b = "y" }, 3.5, "y" },
            { { a = 0 / 0, b = 7 }, 2, 7 }, { { a = 4 }, 4, "x" } }) do
            local st2 = K.settings("kittest_calcbad" .. i); st2:saveSetting("inputs", bad[1]); st2:flush()
            local seen
            local okc, mc = pcall(K.calcApp, { app = "kittest_calcbad" .. i, title = "C", inputs = ins,
                compute = function(v) seen = v return { { "r", "ok" } } end })
            check(okc and seen and seen.a == bad[2] and seen.b == bad[3], "calc: damaged inputs #" .. i .. " -> " .. tostring(seen and seen.a) .. ", " .. tostring(seen and seen.b))
            if okc then K.close(mc) end
        end
    end

    -- K.work / K.busy: only K.work goes through runWhenOnline ---------------------
    do
        local NM = require("ui/network/manager")
        local real, calls = NM.runWhenOnline, 0
        NM.runWhenOnline = function(self, f) calls = calls + 1 return real(self, f) end
        local res
        K.busy("Making…", function() return 1, nil, 3 end, function(a, b, c) res = { a, b, c } end)
        check(calls == 0 and res and res[1] == 1 and res[2] == nil and res[3] == 3, "busy: runs with no network call, done gets every result")
        res = nil
        K.work("Making…", function() return 5 end, function(a) res = a end, { offline = true })
        check(calls == 0 and res == 5, "work offline=true: no network call")
        res = nil
        K.work("Loading…", function() return 6 end, function(a) res = a end)
        check(calls == 1 and res == 6, "work: still goes through runWhenOnline")
        K.busy("Making…", function() error("boom") end, function() res = "done ran" end)
        local top = ui.shown[#ui.shown]
        check(calls == 1 and res == 6 and top and top.__name == "InfoMessage" and tostring(top.text) == "Error: boom", "busy: an error is a message, done not run (" .. tostring(top and top.text) .. ")")
        if top and top.__name == "InfoMessage" then require("ui/uimanager"):close(top) end
        local open = 0
        for _, w in ipairs(ui.shown) do if w.__name == "InfoMessage" and tostring(w.text) == "Making…" then open = open + 1 end end
        check(open == 0, "busy: the working message is closed")
        NM.runWhenOnline = real
    end

    -- K.records cleaning --------------------------------------------------------
    local o = { fields = { { key = "date", label = "Date", default = "2026-01-01" }, { key = "odo", label = "Odo", num = true, default = 0 },
            { key = "name", label = "Name" } },
        text = function(r) return r.date .. " " .. string.format("%d", r.odo) .. " " .. r.name end,
        sort = function(a, b) return a.date > b.date end }
    local clean = K._cleanRecords
    local out, ch = clean(o, nil)
    check(#out == 0 and not ch, "records: no list = empty, nothing repaired")
    out, ch = clean(o, "junk")
    check(#out == 0 and ch, "records: a string instead of the list = empty, repaired")
    local good = { { date = "2026-02-01", odo = 120, name = "a", created = 5 }, { date = "2026-03-01", odo = 7, name = "b", extra = { 1, 2 } } }
    local before = copy(good)
    out, ch = clean(o, good)
    check(not ch and deepEq(out, before), "records: a good list comes back unchanged")
    out, ch = clean(o, { 5, "x", true, { date = "2026-04-01", odo = "12", name = "c" }, {}, { date = "2026-05-01", odo = 3 },
        { date = 99, odo = {}, name = "d", created = "now" }, { date = { 1 }, odo = 1, name = "e" }, [9] = { date = "2026-06-01", odo = 1, name = "f" },
        foo = { date = "x", odo = 1, name = "g" } })
    local names = {}
    for _, r in ipairs(out) do names[#names + 1] = r.name end
    check(ch, "records: damaged list is reported as repaired")
    check(table.concat(names, ",") == "c,d,e,f", "records: keep c,d,e,f (got " .. table.concat(names, ",") .. ")")
    check(out[1] and out[1].odo == 12, "records: a number field read from text")
    check(out[2] and out[2].date == "99" and out[2].odo == 0 and out[2].created == nil, "records: wrong types repaired in d")
    check(out[3] and out[3].date == "2026-01-01", "records: a table in a text field gets the default")
    -- an entry the sort can't compare is dropped, the others kept
    local o2 = { fields = { { key = "n", label = "N" } }, text = function(r) return tostring(r.n) end,
        sort = function(a, b) return a.n < b.n end }
    out = clean(o2, { { n = "b" }, { n = "a" }, { n = true }, { n = "c" } })
    -- true in a text field becomes the default "", which still sorts with the other strings
    check(#out == 4, "records: a boolean text value is repaired, not dropped (" .. #out .. ")")
    local o3 = { fields = { { key = "n", label = "N", num = true } }, text = function(r) return tostring(r.n) end,
        sort = function(a, b) return a.k < b.k end }
    out = clean(o3, { { n = 1, k = "a" }, { n = 2, k = 5 }, { n = 3, k = "b" } })
    check(#out == 2 and out[1].k == "a" and out[2].k == "b", "records: the entry the order can't compare is dropped")
    -- o.valid
    local o4 = { fields = { { key = "n", label = "N", num = true } }, text = function(r) return tostring(r.n) end,
        valid = function(r) return r.n >= 0 end }
    out = clean(o4, { { n = 1 }, { n = -4 } })
    check(#out == 1 and out[1].n == 1, "records: o.valid rejects an entry")
    -- K.records on a damaged file opens and shows the good entries
    local st = K.settings("kittest_rec")
    st:saveSetting("records", { { date = "2026-02-01", odo = 1, name = "keep" }, 7, { odo = "x" } }); st:flush()
    local m = K.records{ app = "kittest_rec", title = "T", fields = o.fields, text = o.text, sort = o.sort,
        summary = function(recs) return "n=" .. recs.nope.x end }
    local labels = table.concat(ui.labels(), "|")
    check(labels:find("2026-02-01 1 keep", 1, true) ~= nil, "records: the good entry is listed")
    check(select(2, labels:gsub("2026", "")) == 1, "records: the damaged entries are not listed")
    K.close(m)

    -- K.game keep: a restore that fails partway rolls back -----------------------
    local function saveGame(app, t) local s = K.settings(app, "game.lua"); s:saveSetting("game", t); s:flush() end
    local function savedGame(app) return K.settings(app, "game.lua"):readSetting("game") end
    -- (a) reassigned locals, through a helper function
    do
        local board, msg, moves = { 1, 2, 3 }, "new game", 0
        local orig = board
        local function load(t)
            board, msg, moves = t.board, "resumed", t.moves
            if #board ~= 3 then error("bad board") end
        end
        saveGame("kittest_a", { board = { 9 }, moves = 4 })
        local G = K.game{ title = "A", paint = function() end, rows = {},
            keep = { app = "kittest_a", get = function() return { board = board, moves = moves } end, set = function(t) load(t) end } }
        check(board == orig and deepEq(board, { 1, 2, 3 }) and msg == "new game" and moves == 0, "keep: failed restore puts the locals back")
        check(not G.resumed, "keep: a failed restore is not 'resumed'")
        check(savedGame("kittest_a") == nil, "keep: the damaged save is removed")
    end
    -- (b) a table changed in place, then set() returns false
    do
        local cells, turn = { 0, 0, 0 }, 1
        saveGame("kittest_b", { c = { 5, 6, "x" }, turn = 2 })
        K.game{ title = "B", paint = function() end, rows = {},
            keep = { app = "kittest_b", get = function() return { c = cells, turn = turn } end,
                set = function(t)
                    turn = t.turn
                    for i = 1, 3 do cells[i] = t.c[i] end
                    for i = 1, 3 do if type(cells[i]) ~= "number" then return false end end
                end } }
        check(deepEq(cells, { 0, 0, 0 }) and turn == 1, "keep: in-place changes rolled back (" .. table.concat(cells, ",") .. " turn " .. tostring(turn) .. ")")
    end
    -- (c) a good save resumes exactly
    do
        local board, moves = { 1, 2, 3 }, 0
        saveGame("kittest_c", { board = { 4, 5, 6 }, moves = 7 })
        local G = K.game{ title = "C", paint = function() end, rows = {},
            keep = { app = "kittest_c", get = function() return { board = board, moves = moves } end,
                set = function(t) if #t.board ~= 3 then return false end board, moves = t.board, t.moves end } }
        check(G.resumed and deepEq(board, { 4, 5, 6 }) and moves == 7, "keep: a good save resumes")
        check(deepEq(savedGame("kittest_c"), { board = { 4, 5, 6 }, moves = 7 }), "keep: a good save is kept")
    end

    -- ktduel: damaged settings and games ----------------------------------------
    local function duel(app, extra)
        local g = { app = app, title = "Duel test", rules = "r", on_close = function() end, names = { "A", "B" },
            new = function() return { turn = 1, n = 0 } end,
            moves = function(s) if type(s.n) ~= "number" then error("bad n") end if s.n >= 3 then return {} end return { 1 } end,
            play = function(s) return { turn = 3 - s.turn, n = s.n + 1 } end,
            over = function(s) if s.n >= 3 then return 0 end end,
            eval = function() return 0 end,
            ai = function() return 1 end,
            paint = function(bb, x, y, w, h, s) K.fill(bb, x, y, w, h, K.WHITE) K.drawText(bb, "n " .. (s.n + 0), 30, x, y, w, 40) end,
            tap = function() return nil end }
        for k, v in pairs(extra or {}) do g[k] = v end
        D.run(g)
        return K.settings(app)
    end
    local function setState(app, t)
        local s = K.settings(app)
        for k, v in pairs(t) do s:saveSetting(k, v) end
        s:flush()
    end
    setState("kitduel_a", { mode = "x", level = 99, score_cpu = { "a", 2, {} }, game = { S = { turn = 1, n = "bad" }, mode = 1, v = 1 } })
    local s = duel("kitduel_a")
    local gm = s:readSetting("game")
    check(type(gm) == "table" and gm.S.n == 0 and gm.mode == 1, "duel: damaged mode and game: a new game in mode 1")
    ui.press("Rules")
    local top = ui.shown[#ui.shown]
    check(top and tostring(top.text):find("0 – 2 (draws 0)", 1, true) ~= nil, "duel: Rules opens with a damaged score, readable count kept")
    if top then require("ui/uimanager"):close(top) end
    setState("kitduel_b", { mode = 1, level = 1, score_cpu = { 3, 1, 2 }, game = { S = { turn = 1, n = 1 }, mode = 1, v = 1 } })
    s = duel("kitduel_b")
    gm = s:readSetting("game")
    check(type(gm) == "table" and gm.S.n == 1, "duel: a good save resumes")
    check(deepEq(s:readSetting("score_cpu"), { 3, 1, 2 }) and s:readSetting("level") == 1, "duel: good score and level kept")
    setState("kitduel_c", { mode = 1, game = { S = { turn = 1, n = 1 }, mode = 1, v = 1 } })
    s = duel("kitduel_c", { valid = function(st) return st.n == 0 end })
    gm = s:readSetting("game")
    check(type(gm) == "table" and gm.S.n == 0, "duel: g.valid rejects a save: new game")
    setState("kitduel_d", { mode = 1, game = { S = { turn = 1, n = 1, bad = true }, mode = 1, v = 1 } })
    s = duel("kitduel_d", { paint = function(bb, x, y, w, h, st) if st.bad then error("paint fails") end end })
    gm = s:readSetting("game")
    check(type(gm) == "table" and gm.S.n == 0, "duel: a save that can't be painted: new game")
    setState("kitduel_e", { mode = 3.5, level = -1, score_2p = "x", game = { S = { turn = 7, n = 1 }, mode = 1, v = 1 } })
    s = duel("kitduel_e")
    gm = s:readSetting("game")
    check(type(gm) == "table" and gm.S.n == 0 and gm.S.turn == 1, "duel: a bad turn: new game")
    print("kit unit checks done")
    return
end

-- ======================================================================= standalone: drive ktmock
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function sh(cmd)
    local p = io.popen(cmd .. " 2>&1"); local s = p:read("*a"); p:close(); return s
end
local function errorsOf(out) return tonumber(out:match(": (%d+) errors,")) end
local TAPS = tonumber(os.getenv("KT_KIT_TAPS") or "") or 300
local ALL = os.getenv("KT_KIT_ALL") == "1"
local function mock(app, dir, taps, env)
    return sh(string.format("HOME='%s' KT_MOCK_DATA='%s' %s timeout 120 luajit tools/ktmock/ktmock.lua %s '' %d", dir, dir, env or "", app, taps))
end
local function tmp() return (sh("mktemp -d"):gsub("%s+$", "")) end
-- damage every saved file under dir, the way a bad write or another app version would:
-- mode 0 cuts each file short, 1 drops named fields, 2 puts values of the wrong type in (or garbage
-- in a file that isn't Lua). Same scheme as the crash hunts' corrupt.lua.
local function damage(dir, mode, seed)
    local rnd = seed * 7919 + 17
    local function rand(k) rnd = (rnd * 1103515245 + 12345) % 2147483648 return math.floor(rnd / 65536) % k end
    local function ser(v)
        local t = type(v)
        if t == "string" then return string.format("%q", v) end
        if t == "number" or t == "boolean" then return tostring(v) end
        if t ~= "table" then return "nil" end
        local o = { "{" }
        for k, x in pairs(v) do
            local ks = type(k) == "string" and ("[" .. string.format("%q", k) .. "]") or ("[" .. tostring(k) .. "]")
            o[#o + 1] = ks .. "=" .. ser(x) .. ","
        end
        o[#o + 1] = "}"
        return table.concat(o)
    end
    local junk = { "x", 0, -1, 99999, "", {}, true, { 1, 2 }, 3.5 }
    local function mutate(v, depth)
        if type(v) ~= "table" or depth > 6 then return v end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            local r = rand(6)
            if mode == 1 and r == 0 and type(k) == "string" then v[k] = nil
            elseif mode == 2 and r == 0 then v[k] = junk[rand(#junk) + 1]
            else v[k] = mutate(v[k], depth + 1) end
        end
        return v
    end
    for path in sh("find '" .. dir .. "' -type f"):gmatch("[^\n]+") do
        local f = io.open(path, "rb"); local s = f:read("*a"); f:close()
        local outs
        if mode == 0 or not path:match("%.lua$") then
            if mode == 2 then outs = "\0\255garbage{{[" .. s:sub(1, 20)
            else outs = s:sub(1, math.floor(#s * (rand(90) + 5) / 100)) end
        else
            local ok, d = pcall(dofile, path)
            if ok and type(d) == "table" then outs = "return " .. ser(mutate(d, 0)) .. "\n"
            else outs = s:sub(1, math.floor(#s / 2)) end
        end
        f = io.open(path, "wb"); f:write(outs); f:close()
    end
end
local function readGame(file, key)
    local ok, d = pcall(dofile, file)
    if ok and type(d) == "table" then return d[key] end
end

-- 1) the unit checks inside ktmock
do
    local d = tmp()
    local out = mock("carlog", d, 0, "KT_MOCK_SCRIPT=apps/kt_kit.koplugin/test.lua")
    check(errorsOf(out) == 0 and out:find("kit unit checks done", 1, true), "kit unit checks in ktmock:\n" .. out)
    sh("rm -rf '" .. d .. "'")
end

-- 1b) day numbers under far-apart time zones
for _, tz in ipairs({ "UTC", "Etc/GMT+12", "Etc/GMT-14", "America/Montreal", "Europe/London", "Australia/Sydney" }) do
    local d = tmp()
    local out = mock("carlog", d, 0, "TZ=" .. tz .. " KT_MOCK_SCRIPT=apps/kt_kit.koplugin/test.lua KT_KIT_STEP=dates")
    check(errorsOf(out) == 0 and out:find("kit date checks done " .. tz, 1, true), "date checks under TZ=" .. tz .. ":\n" .. out)
    sh("rm -rf '" .. d .. "'")
end

-- the apps that use the kit pieces
local function appsUsing(pat)
    local list = {}
    for line in sh("grep -l '" .. pat .. "' apps/kt_*.koplugin/app.lua apps/kt_*.koplugin/main.lua"):gmatch("[^\n]+") do
        local a = line:match("apps/kt_([%w]+)%.koplugin/")
        if a and a ~= "kit" then list[#list + 1] = a end
    end
    table.sort(list)
    local u, seen = {}, {}
    for _, a in ipairs(list) do if not seen[a] then seen[a] = true; u[#u + 1] = a end end
    return u
end
local function sample(list, k)
    if ALL or #list <= k then return list end
    local out = {}
    for i = 1, k do out[i] = list[math.floor((i - 1) * #list / k) + 1] end
    return out
end

-- 2) duel apps: play, reopen undamaged (the game comes back as it was), damage (3 ways), reopen
local duels = appsUsing('require("ktduel")')
check(#duels >= 10, "duel apps found (" .. #duels .. ")")
local resumedSame, dropped = 0, 0
for _, a in ipairs(sample(duels, 16)) do
    local d = tmp()
    local out = mock(a, d, TAPS)
    check(errorsOf(out) == 0, a .. ": first run\n" .. out)
    local file = d .. "/" .. a .. "/state.lua"
    local before = readGame(file, "game")
    sh(string.format("cp -r '%s' '%s.keep'", d, d))
    -- undamaged reopen with no taps: no save dropped; when a person is to move, the same game
    out = mock(a, d, 0, "KT_MOCK_VERBOSE=1")
    check(errorsOf(out) == 0, a .. ": undamaged reopen\n" .. out)
    if out:find("saved game dropped", 1, true) then dropped = dropped + 1; print("NOTE " .. a .. ": undamaged save dropped: " .. (out:match("saved game dropped:[^\n]*") or "")) end
    local after = readGame(file, "game")
    local mode = readGame(file, "mode") or 1
    if type(before) == "table" and type(before.S) == "table" then
        local t = before.S.turn
        local human = mode == 3 or (mode == 1 and t == 1) or (mode == 2 and t == 2)
        if human then
            check(type(after) == "table" and deepEq(after.S, before.S), a .. ": undamaged save resumes unchanged")
            resumedSame = resumedSame + 1
        end
    end
    for m = 0, 2 do
        sh(string.format("rm -rf '%s' && cp -r '%s.keep' '%s'", d, d, d))
        damage(d, m, m + 1)
        out = mock(a, d, 60, "KT_MOCK_SEED=" .. (99 + m))
        check(errorsOf(out) == 0, a .. ": reopen after damage mode " .. m .. "\n" .. out)
    end
    sh(string.format("rm -rf '%s' '%s.keep'", d, d))
end
check(dropped == 0, "no undamaged duel save dropped")
print(string.format("duel apps: %d tested of %d, %d resumed unchanged", #sample(duels, 16), #duels, resumedSame))

-- 3) record apps: add entries, reopen (entries unchanged), damage, reopen
local commaApps = 0
local recs = appsUsing("K\\.records") -- a grep pattern (it was "K%.records", which matched no app)
check(#recs >= 10, "record apps found (" .. #recs .. ")")
for _, a in ipairs(sample(recs, 8)) do
    local d = tmp()
    local out = mock(a, d, 0, "KT_MOCK_SCRIPT=apps/kt_kit.koplugin/test.lua KT_KIT_STEP=addrecords")
    check(errorsOf(out) == 0, a .. ": add entries\n" .. out)
    local file = d .. "/" .. a .. "/state.lua"
    local function entries()
        local ok, t = pcall(dofile, file)
        if not (ok and type(t) == "table") then return nil end
        for _, v in pairs(t) do if type(v) == "table" and type(v[1]) == "table" then return v end end
    end
    local before = entries()
    check(type(before) == "table" and #before >= 3, a .. ": three entries saved")
    sh(string.format("cp -r '%s' '%s.keep'", d, d))
    out = mock(a, d, 0, "KT_MOCK_SCRIPT=apps/kt_kit.koplugin/test.lua KT_KIT_STEP=addrecords")
    local after = entries()
    check(errorsOf(out) == 0 and type(after) == "table" and #after == #before + 3, a .. ": reopened, the entries kept and three more added")
    for _, r in ipairs(before or {}) do
        local found = false
        for _, x in ipairs(after or {}) do if deepEq(r, x) then found = true break end end
        check(found, a .. ": an entry comes back unchanged")
    end
    -- a number typed as "12,50" is saved as 12.5; "12,5,0" is refused and saves nothing
    local before2 = entries() or {}
    out = mock(a, d, 0, "KT_MOCK_SCRIPT=apps/kt_kit.koplugin/test.lua KT_KIT_STEP=comma")
    local nf = tonumber(out:match("comma: (%d+) number fields") or "")
    local after2 = entries() or {}
    check(errorsOf(out) == 0 and nf and #after2 == #before2 + 1, a .. ": comma entry saved once\n" .. out)
    if nf and nf > 0 then
        local newest
        for _, r in ipairs(after2) do
            local seen = false
            for _, x in ipairs(before2) do if deepEq(r, x) then seen = true break end end
            if not seen then newest = r end
        end
        local has = false
        for _, v in pairs(newest or {}) do if v == 12.5 then has = true end end
        check(has, a .. ": \"12,50\" saved as 12.5")
        commaApps = commaApps + 1
    end
    for m = 0, 2 do
        sh(string.format("rm -rf '%s' && cp -r '%s.keep' '%s'", d, d, d))
        damage(d, m, m + 1)
        out = mock(a, d, 40, "KT_MOCK_SEED=" .. (7 + m))
        check(errorsOf(out) == 0, a .. ": reopen after damage mode " .. m .. "\n" .. out)
    end
    sh(string.format("rm -rf '%s' '%s.keep'", d, d))
end

print(string.format("record apps: %d tested of %d, %d with number fields read \"12,50\" as 12.5", #sample(recs, 8), #recs, commaApps))

-- 4) calculator apps: use, damage (3 ways), reopen
local calcs = appsUsing("K\\.calcApp")
check(#calcs >= 10, "calculator apps found (" .. #calcs .. ")")
for _, a in ipairs(sample(calcs, 6)) do
    local d = tmp()
    local out = mock(a, d, 40)
    check(errorsOf(out) == 0, a .. ": first run\n" .. out)
    sh(string.format("cp -r '%s' '%s.keep'", d, d))
    for m = 0, 2 do
        sh(string.format("rm -rf '%s' && cp -r '%s.keep' '%s'", d, d, d))
        damage(d, m, m + 1)
        out = mock(a, d, 30, "KT_MOCK_SEED=" .. (31 + m))
        check(errorsOf(out) == 0, a .. ": reopen after damage mode " .. m .. "\n" .. out)
    end
    sh(string.format("rm -rf '%s' '%s.keep'", d, d))
end
print(string.format("calc apps: %d tested of %d", #sample(calcs, 6), #calcs))

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
