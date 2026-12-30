-- Library Loans: Track borrowed library books and due dates; colour warns before fines, renew in one tap
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local st = K.settings("libraryloans")
    local books = st:readSetting("books") or {}
    local G
    local PER = 8
    local page = 1
    local function save() st:saveSetting("books", books); st:flush() end
    local function left(b) return K.dayNum(b.due) - K.dayNum(K.today()) end
    local function paint(bb, x, y, w, h)
        table.sort(books, function(a, b) return left(a) < left(b) end)
        if #books == 0 then K.empty(bb, x, y, w, h, "▤", "No library books out", "Tap ＋ Book when you borrow one; the soonest due date stays at the top, so nothing goes overdue.") return end
        local rh = math.floor((h - 40) / PER)
        page = math.min(page, math.ceil(#books / PER))
        for k = 1, PER do
            local b = books[(page - 1) * PER + k]
            if not b then break end
            local ry = y + (k - 1) * rh
            local d = left(b)
            local c = d < 0 and K.C.red or (d <= 3 and K.C.orange or (d <= 7 and K.C.yellow or K.C.green))
            K.rbox(bb, x + 12, ry + 4, w - 24, rh - 8, K.WHITE, c, 4, 14)
            K.rrect(bb, x + 12, ry + 4, 22, rh - 8, c, 10)
            K.drawTextL(bb, b.title, 28, x + 50, ry + 12, K.BLACK, true)
            K.drawTextL(bb, (b.lib ~= "" and (b.lib .. " · ") or "") .. "due " .. b.due .. (b.renewed and (" · renewed " .. b.renewed .. "×") or ""), 20, x + 50, ry + rh - 38, K.DARK)
            local t = d < 0 and ("overdue " .. (-d) .. "d") or (d == 0 and "due today" or (d .. " days"))
            K.drawTextL(bb, t, 24, x + w - 40 - K.textWidth(t, 24, true), ry + 16, c, true)
        end
    end
    local function tap(tx, ty)
        local rh = math.floor((G.bh - 40) / PER)
        local idx = (page - 1) * PER + math.floor(ty / rh) + 1
        local b = books[idx]
        if not b then return end
        K.choose(b.title, { "Renew (+14 days)", "Returned ✓", "Edit due date" }, function(j)
            if j == 1 then b.due = K.ymd(math.max(K.dayNum(b.due), K.dayNum(K.today())) + 14); b.renewed = (b.renewed or 0) + 1
            elseif j == 2 then table.remove(books, idx)
            else K.input("Due date (YYYY-MM-DD)", "", function(t) if K.dayNum(t) then b.due = t; save(); G.redraw() end end, b.due) return end
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Library Loans", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Book", callback = function() K.form("Borrowed book", { { "Title", "" }, { "Library", "" }, { "Loan days", 21, num = true } }, function(v)
              if v[1] == "" then return end
              local days, bad = typed(v[3], "Loan days", true); if bad then return end
              books[#books + 1] = { title = v[1], lib = v[2], due = K.ymd(K.dayNum(K.today()) + (days or 21)) }; save(); G.redraw()
          end) end },
          { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() page = page + 1; G.redraw() end } } } }
    G.set("Soonest due at the top · tap a book to renew or return"); G.show()
end
