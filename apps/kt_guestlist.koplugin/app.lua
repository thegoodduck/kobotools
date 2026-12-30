-- Guest List: Plan a party: invite guests, track RSVPs (yes / maybe / no), plus-ones and dietary needs in colour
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
    local st = K.settings("guestlist")
    local s = st:readSetting("s") or { event = "My party", guests = {} }
    local ST = { { "invited", K.LIGHT }, { "yes", K.C.green }, { "maybe", K.C.yellow }, { "no", K.C.red } }
    local page = 1
    local PER = 9
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local cnt, heads = { 0, 0, 0, 0 }, 0
        for _, g in ipairs(s.guests) do cnt[g.st] = cnt[g.st] + 1; if g.st == 2 then heads = heads + 1 + (g.plus or 0) end end
        K.drawText(bb, s.event, 32, x, y + 4, w, 44, K.C.purple, true)
        local lx = x + 20
        for i, t in ipairs(ST) do K.rrect(bb, lx, y + 54, 26, 26, t[2], 6); K.drawTextL(bb, t[1] .. " " .. cnt[i], 20, lx + 32, y + 54, K.DARK); lx = lx + (w - 40) / 4 end
        K.drawText(bb, heads .. " people coming (with plus-ones)", 24, x, y + 90, w, 34, K.C.green, true)
        local rh = math.floor((h - 180) / PER)
        page = math.min(page, math.max(1, math.ceil(#s.guests / PER)))
        for k = 1, PER do
            local g = s.guests[(page - 1) * PER + k]
            if not g then break end
            local ry = y + 136 + (k - 1) * rh
            local c = ST[g.st][2]
            K.rbox(bb, x + 12, ry + 4, w - 24, rh - 8, K.WHITE, c, 4, 12)
            K.rrect(bb, x + 12, ry + 4, 20, rh - 8, c, 8)
            K.drawTextL(bb, g.name .. ((g.plus or 0) > 0 and (" +" .. g.plus) or ""), 26, x + 46, ry + 10, K.BLACK, true)
            if g.diet and g.diet ~= "" then K.drawTextL(bb, g.diet, 22, x + 46, ry + rh - 34, K.DARK) end
            local t = ST[g.st][1]
            K.drawTextL(bb, t, 22, x + w - 40 - K.textWidth(t, 22, true), ry + rh / 2 - 14, g.st == 1 and K.DARK or c, true)
        end
    end
    local function tap(tx, ty)
        local rh = math.floor((G.bh - 180) / PER)
        local idx = (page - 1) * PER + math.floor((ty - 136) / rh) + 1
        local g = s.guests[idx]
        if not g or ty < 136 then return end
        K.choose(g.name, { "RSVP: yes", "RSVP: maybe", "RSVP: no", "Edit", "Remove" }, function(j)
            if j <= 3 then g.st = j + 1
            elseif j == 4 then K.form("Guest", { { "Name", g.name }, { "Plus-ones", g.plus or 0, num = true }, { "Dietary needs", g.diet or "" } }, function(v) local plus, bad = typed(v[2], "Plus-ones", true); if bad then return end g.name, g.plus, g.diet = v[1], plus or 0, v[3]; save(); G.redraw() end) return
            else table.remove(s.guests, idx) end
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Guest List", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Guests", callback = function() K.input("Names (comma separated)", "", function(t) for n in t:gmatch("[^,]+") do n = n:gsub("^%s+", ""):gsub("%s+$", ""); if n ~= "" then s.guests[#s.guests + 1] = { name = n, st = 1, plus = 0 } end end save(); G.redraw() end) end },
          { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() page = page + 1; G.redraw() end },
          { text = "Event…", callback = function() K.input("Event name", "", function(t) if t ~= "" then s.event = t; save(); G.redraw() end end, s.event) end } } } }
    G.set("Tap a guest to record their RSVP"); G.show()
end
