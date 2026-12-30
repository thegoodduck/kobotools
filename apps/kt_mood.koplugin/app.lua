-- Mood Tracker: Year in pixels: log your mood each day as a colour
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("mood")
    local moods = st:readSetting("moods") or {}
    local MOOD = { { "Awful", K.C.purple }, { "Bad", K.C.blue }, { "Okay", K.C.yellow }, { "Good", K.C.lime }, { "Great", K.C.green } }
    local year = tonumber(os.date("%Y"))
    local G
    local function paint(bb, x, y, w, h)
        local lh = 60
        local cw = math.floor((w - 60) / 12)
        local ch = math.floor((h - lh - 40) / 31)
        local MN = { "J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D" }
        for mth = 1, 12 do K.drawText(bb, MN[mth], 26, x + 60 + (mth - 1) * cw, y, cw, 36, K.BLACK, true) end
        for d = 1, 31 do
            if d % 5 == 1 then K.drawText(bb, tostring(d), 20, x, y + 40 + (d - 1) * ch, 56, ch, K.DARK) end
            for mth = 1, 12 do
                local t = os.time{ year = year, month = mth, day = d, hour = 12 }
                if tonumber(os.date("%m", t)) == mth then
                    local key = string.format("%04d-%02d-%02d", year, mth, d)
                    local v = moods[key]
                    K.box(bb, x + 60 + (mth - 1) * cw + 2, y + 40 + (d - 1) * ch + 1, cw - 4, ch - 2, v and MOOD[v][2] or K.GRAY_E, key == K.today() and K.C.red or K.WHITE, key == K.today() and 3 or 1)
                end
            end
        end
        for i, md in ipairs(MOOD) do
            local lx = x + (i - 1) * math.floor(w / 5)
            K.fill(bb, lx + 10, y + h - 40, 30, 30, md[2])
            K.drawTextL(bb, md[1], 22, lx + 48, y + h - 38, K.BLACK)
        end
    end
    local function setToday(i)
        moods[K.today()] = i; st:saveSetting("moods", moods); st:flush(); G.set("Today: " .. MOOD[i][1])
        local back = year ~= tonumber(os.date("%Y")) -- logging while browsing an old year: show this year's grid
        year = tonumber(os.date("%Y")); G.redraw(back)
    end
    -- the title keeps the current year, so say which year the grid shows (the "◀ 2025" button kept
    -- its label after going back, and nothing on screen said the grid now showed 2025, 2024 ...)
    local function showYear()
        if year == tonumber(os.date("%Y")) then G.set(moods[K.today()] and ("Today: " .. MOOD[moods[K.today()]][1]) or "How do you feel today?")
        else G.set("Showing " .. year .. " — tap This year to come back") end
    end
    local row = {}
    for i, md in ipairs(MOOD) do row[i] = { text = md[1], bg = md[2], callback = function() setToday(i) end } end
    G = K.game{ title = "Mood " .. year, color = K.C.green, paint = paint, on_close = on_close, rows = { row,
        { { text = "◀ Year", callback = function() year = year - 1; showYear(); G.redraw(true) end }, { text = "This year", callback = function() year = tonumber(os.date("%Y")); showYear(); G.redraw(true) end },
          { text = "Stats", callback = function()
            local c = { 0, 0, 0, 0, 0 } local n = 0
            for k, v in pairs(moods) do if k:sub(1, 4) == tostring(year) then c[v] = c[v] + 1; n = n + 1 end end
            local t = { year .. ": " .. n .. " days logged" }
            for i, md in ipairs(MOOD) do t[#t + 1] = string.format("%-6s %3d  %s", md[1], c[i], string.rep("█", math.floor(c[i] / math.max(1, n) * 30))) end
            K.viewer("Mood stats", table.concat(t, "\n"), { mono = true }) end } } } }
    showYear(); G.show()
end
