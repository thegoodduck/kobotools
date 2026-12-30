-- Tournament Bracket: Knock-out brackets for 4, 8 or 16 players or teams: tap winners and watch them advance to the final
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bracket")
    -- a damaged file is repaired in place: every readable name and result is kept, the field is padded with byes
    local function repair(t)
        if type(t) ~= "table" then t = {} end
        local n, w = {}, {}
        if type(t.names) == "table" then
            for i = 1, 16 do
                local p = t.names[i]
                if type(p) == "number" then p = tostring(p) end
                if type(p) == "string" and p ~= "" then n[#n + 1] = p end
            end
        end
        if #n == 0 then n = { "Ana", "Ben", "Cleo", "Dev", "Eli", "Fay", "Gus", "Hana" } end
        local size = #n <= 4 and 4 or (#n <= 8 and 8 or 16)
        while #n < size do n[#n + 1] = "(bye)" end
        if type(t.wins) == "table" then
            for k, v in pairs(t.wins) do if type(k) == "string" and k:match("^%d+:%d+$") and type(v) == "string" then w[k] = v end end
        end
        return { names = n, wins = w }
    end
    local s = repair(st:readSetting("s"))
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function rounds() local n = #s.names; local r = 0; while n > 1 do n = n / 2; r = r + 1 end return r end
    -- slot(r, i): who is in match slot i of round r (round 1 = names)
    local function slot(r, i)
        if r == 1 then return s.names[i] end
        local w = s.wins[(r - 1) .. ":" .. i]
        return w
    end
    local function paint(bb, x, y, w, h)
        local R = rounds()
        local colw = (w - 20) / (R + 1)
        for r = 1, R + 1 do
            local n = #s.names / 2 ^ (r - 1)
            local gap = (h - 20) / n
            for i = 1, n do
                local cy = y + 10 + (i - 0.5) * gap
                local cx = x + 10 + (r - 1) * colw
                local name = slot(r, i)
                local col = r == R + 1 and K.C.yellow or K.LSEQ[(r - 1) % #K.LSEQ + 1]
                K.rbox(bb, cx + 4, cy - 22, colw - 14, 44, name and col or K.WHITE, K.GRAY, 2, 10)
                K.drawText(bb, name and name:sub(1, 12) or "—", math.min(24, math.floor(colw / 7)), cx + 4, cy - 22, colw - 14, 44, K.BLACK, r == R + 1)
                if r <= R and i % 2 == 0 then
                    local py = y + 10 + (i - 1.5) * gap
                    K.fill(bb, cx + colw - 10, py, 3, gap, K.GRAY)
                    K.fill(bb, cx + colw - 10, (py + cy) / 2, 14, 3, K.GRAY)
                end
            end
        end
        local champ = slot(R + 1, 1)
        if champ then K.drawText(bb, "★ " .. champ .. " wins! ★", 30, x, y + h - 50, w, 40, K.C.orange, true) end
    end
    local function tap(tx, ty)
        local R = rounds()
        local colw = (G.bw - 20) / (R + 1)
        local r = math.floor((tx - 10) / colw) + 1
        if r < 1 or r > R then return end
        local n = #s.names / 2 ^ (r - 1)
        local gap = (G.bh - 20) / n
        local i = math.floor((ty - 10) / gap) + 1
        if i < 1 or i > n or not slot(r, i) then return end
        local other = slot(r, i % 2 == 1 and i + 1 or i - 1)
        if not other then return end
        local key = r .. ":" .. math.ceil(i / 2)
        s.wins[key] = slot(r, i)
        -- clear later rounds that depended on this match
        local j = math.ceil(i / 2)
        for rr = r + 1, R do j = math.ceil(j / 2); s.wins[rr .. ":" .. j] = nil end
        save(); G.redraw()
    end
    local function setNames(t)
        local n = {}
        for p in t:gmatch("[^,\n]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" then n[#n + 1] = p end end
        local size = #n <= 4 and 4 or (#n <= 8 and 8 or 16)
        while #n < size do n[#n + 1] = "(bye)" end
        while #n > 16 do table.remove(n) end
        s.names, s.wins = n, {}
        save(); G.redraw(true)
    end
    G = K.game{ title = "Tournament Bracket", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Players…", callback = function() K.input("Players or teams (comma separated, up to 16)", "", setNames, table.concat(s.names, ", "), false, true) end },
          { text = "Shuffle", callback = function() K.shuffle(s.names); s.wins = {}; save(); G.redraw(true) end },
          { text = "Reset results", callback = function() s.wins = {}; save(); G.redraw(true) end } } } }
    G.set("Tap the winner of each match"); G.show()
end
