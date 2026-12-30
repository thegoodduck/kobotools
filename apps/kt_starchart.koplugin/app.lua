-- Star Chart: A colourful weekly reward chart for kids: tap to give stars, set a goal and see the totals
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
    local st = K.settings("starchart")
    local kids = st:readSetting("kids") or { "Alex", "Sam" }
    local stars = st:readSetting("stars") or {}
    local goal = st:readSetting("goal", 15)
    local week = 0
    local G
    local KC = { K.C.red, K.C.blue, K.C.green, K.C.purple, K.C.orange, K.C.teal }
    local function save() st:saveSetting("kids", kids); st:saveSetting("stars", stars); st:saveSetting("goal", goal); st:flush() end
    local function monday()
        local today = K.dayNum(K.today())
        local wd = (tonumber(K.dayDate("%w", today)) + 6) % 7
        return today - wd + week * 7
    end
    local function starPoly(bb, cx, cy, r, col)
        local p = {}
        for k = 0, 9 do local a = -math.pi / 2 + k * math.pi / 5; local rr = k % 2 == 0 and r or r * 0.45; p[#p + 1] = cx + rr * math.cos(a); p[#p + 1] = cy + rr * math.sin(a) end
        K.poly(bb, p, col)
    end
    local function geom(w, h) local nk = math.max(1, #kids); local cw = math.floor((w - 190) / 7); local rh = math.floor(math.min(200, (h - 80) / nk)); return cw, rh end
    local function paint(bb, x, y, w, h)
        local m = monday()
        local cw, rh = geom(w, h)
        K.drawText(bb, "Week of " .. K.dayDate("%d %b %Y", m), 30, x, y + 4, w, 40, K.C.navy, true)
        for d = 0, 6 do K.drawText(bb, K.dayDate("%a", (m + d)), 22, x + 150 + d * cw, y + 46, cw, 30, K.DARK, true) end
        for i, kname in ipairs(kids) do
            local ky = y + 80 + (i - 1) * rh
            local col = KC[(i - 1) % #KC + 1]
            K.rrect(bb, x + 10, ky + 6, 130, rh - 12, col, 14)
            K.drawText(bb, kname, 26, x + 10, ky + 6, 130, rh * 0.5, K.WHITE, true)
            local tot = 0
            for d = 0, 6 do tot = tot + (stars[kname .. "|" .. K.ymd(m + d)] or 0) end
            K.drawText(bb, "★ " .. tot .. "/" .. goal, 22, x + 10, ky + rh * 0.45, 130, rh * 0.45, K.WHITE, true)
            for d = 0, 6 do
                local cx = x + 150 + d * cw
                local n = stars[kname .. "|" .. K.ymd(m + d)] or 0
                K.rbox(bb, cx + 3, ky + 6, cw - 6, rh - 12, (m + d) == K.dayNum(K.today()) and K.C.lyellow or K.WHITE, K.LIGHT, 2, 10)
                local r = math.min(cw, rh) * 0.2
                for k = 1, n do
                    local sx = cx + cw / 2 + (k - (n + 1) / 2) * r * 1.6
                    starPoly(bb, sx, ky + rh / 2, r, col)
                end
            end
            if tot >= goal then K.drawText(bb, "GOAL!", 22, x + 10, ky + rh - 34, 130, 24, K.C.yellow, true) end
            -- goal bar
            K.fill(bb, x + 150, ky + rh - 10, math.floor((7 * cw - 6) * math.min(1, tot / goal)), 5, tot >= goal and K.C.yellow or col)
        end
    end
    local function tap(tx, ty)
        local cw, rh = geom(G.bw, G.bh)
        local i = math.floor((ty - 80) / rh) + 1
        local d = math.floor((tx - 150) / cw)
        if i < 1 or i > #kids or d < 0 or d > 6 then return end
        local key = kids[i] .. "|" .. K.ymd(monday() + d)
        stars[key] = ((stars[key] or 0) + 1) % 4
        if stars[key] == 0 then stars[key] = nil end
        save(); G.redraw()
    end
    G = K.game{ title = "Star Chart", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀ Week", callback = function() week = week - 1; G.redraw() end }, { text = "This week", callback = function() week = 0; G.redraw() end }, { text = "Week ▶", callback = function() week = week + 1; G.redraw() end } },
        { { text = "Children…", callback = function() K.input("Names, separated by commas (up to 6)", "", function(t) local n = {} for p in t:gmatch("[^,]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" and #n < 6 then n[#n + 1] = p end end if #n > 0 then kids = n; save(); G.redraw(true) end end, table.concat(kids, ", ")) end },
          { text = "Weekly goal", callback = function() K.input("Stars needed for the weekly reward", "", function(t) local v = typed(t, "Weekly goal", true); if v and v > 0 then goal = math.floor(v); save(); G.redraw() end end, tostring(goal), true) end } } } }
    G.set("Tap a day to add a star (up to 3; a 4th tap clears)"); G.show()
end
