-- Oware: the West African sowing game (Abapa rules): capture pits of 2 or 3 on your opponent's side; 25 seeds win. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    -- pits 1..6: player 1's row (bottom, left to right); 7..12: player 2's row (top, right to left).
    -- Seeds travel counter-clockwise: 1 → 6 → 7 → 12 → 1.
    local function own(p, i) return p == 1 and i <= 6 or p == 2 and i >= 7 end
    local function sideSum(pits, p)
        local n, a = 0, p == 1 and 0 or 6
        for i = a + 1, a + 6 do n = n + pits[i] end
        return n
    end
    -- sow from pit i; returns new pits, seeds captured, last pit
    local function sow(pits, i, p)
        local b = {}
        for k = 1, 12 do b[k] = pits[k] end
        local n = b[i]
        b[i] = 0
        local pos = i
        while n > 0 do
            pos = pos % 12 + 1
            if pos ~= i then b[pos] = b[pos] + 1; n = n - 1 end -- the starting pit is skipped on laps
        end
        local cap = 0
        if not own(p, pos) and (b[pos] == 2 or b[pos] == 3) then
            local taken = {}
            local q = pos
            while not own(p, q) and (b[q] == 2 or b[q] == 3) do
                taken[#taken + 1] = q
                cap = cap + b[q]
                q = q == 1 and 12 or q - 1
            end
            -- grand slam: taking every seed on the other side is allowed, but captures nothing
            if cap < sideSum(b, 3 - p) then for _, t in ipairs(taken) do b[t] = 0 end
            else cap = 0 end
        end
        return b, cap, pos
    end
    local function moves(s)
        local out = {}
        local p = s.turn
        local hungry = sideSum(s.pits, 3 - p) == 0
        for i = 1, 12 do
            if own(p, i) and s.pits[i] > 0 then
                local ok = true
                if hungry then
                    -- the opponent has nothing: you must give them seeds if you can
                    local b = sow(s.pits, i, p)
                    ok = sideSum(b, 3 - p) > 0
                end
                if ok then out[#out + 1] = { i } end
            end
        end
        return out
    end
    local function play(s, m)
        local b, cap = sow(s.pits, m[1], s.turn)
        local st = { s.store[1], s.store[2] }
        st[s.turn] = st[s.turn] + cap
        return { pits = b, store = st, turn = 3 - s.turn, ply = s.ply + 1, cap = cap }
    end
    -- final tally when the game stops early: who keeps the seeds still on the board
    local function tally(s)
        local st = { s.store[1], s.store[2] }
        if s.ply >= 300 then
            st[1] = st[1] + sideSum(s.pits, 1); st[2] = st[2] + sideSum(s.pits, 2)
        else
            -- the player to move can't feed an empty opponent (or has nothing): they take what is left
            st[s.turn] = st[s.turn] + sideSum(s.pits, 1) + sideSum(s.pits, 2)
        end
        return st
    end
    local function over(s)
        if s.store[1] >= 25 then return 1 end
        if s.store[2] >= 25 then return 2 end
        if s.store[1] == 24 and s.store[2] == 24 then return 0 end
        if s.ply >= 300 or #moves(s) == 0 then
            local st = tally(s)
            if st[1] > st[2] then return 1 elseif st[2] > st[1] then return 2 end
            return 0
        end
    end
    local function eval(s)
        local e = (s.store[1] - s.store[2]) * 100
        -- seeds kept at home are future moves; pits of 1-2 on your side are targets for the opponent
        for i = 1, 12 do
            local v = s.pits[i]
            local sgn = i <= 6 and 1 or -1
            e = e + sgn * v * 3
            if v == 1 or v == 2 then e = e - sgn * 6 end
            if v >= 12 then e = e + sgn * 25 end -- a big pit can lap round for a large capture
        end
        return e
    end

    local function geom(w, h)
        local pit = math.floor(math.min((w - 30) / 7.8, h / 3.4))
        local ox = math.floor((w - pit * 7.8) / 2)
        local oy = math.floor((h - pit * 3.0) / 2)
        return pit, ox, oy
    end
    -- pit centre on screen: top row shows 12..7 from left to right, bottom row 1..6
    local function pitXY(i, pit, ox, oy)
        local col = i <= 6 and i or (13 - i)
        return ox + math.floor(pit * 0.9) + math.floor((col - 0.5) * pit), oy + math.floor(pit * (i <= 6 and 2.05 or 0.95))
    end
    local WOOD, DARKW, HOLE = K.rgb(0xC8, 0x92, 0x5A), K.rgb(0x8A, 0x5A, 0x2E), K.rgb(0x6E, 0x42, 0x1E)
    local SEED = K.rgb(0xF2, 0xE6, 0xC8)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okState(s)
        if not okn(s.turn, 1, 2) or not okn(s.ply, 0, 1e6) or type(s.pits) ~= "table" or type(s.store) ~= "table" then return false end
        if s.cap ~= nil and not okn(s.cap, 0, 48) then return false end
        local n = 0
        for i = 1, 12 do if not okn(s.pits[i], 0, 48) then return false end n = n + s.pits[i] end
        for p = 1, 2 do if not okn(s.store[p], 0, 48) then return false end n = n + s.store[p] end
        return n == 48 -- every seed is somewhere
    end
    -- a damaged save is repaired before the duel engine reads it: settings out of range go back
    -- to their defaults, the score keeps its readable numbers, a damaged saved game is dropped for a new one
    do
        local st = K.settings("oware")
        local dirty = false
        for _, k in ipairs({ "mode", "level" }) do
            local v = st:readSetting(k)
            if v ~= nil and not okn(v, 1, 3) then st:delSetting(k); dirty = true end
        end
        for _, k in ipairs({ "score_cpu", "score_2p" }) do
            local v = st:readSetting(k)
            if v ~= nil then
                local f = type(v) == "table" and v or {}
                for i = 1, 3 do if type(f[i]) ~= "number" then f[i] = 0; dirty = true end end
                if f ~= v then dirty = true end
                st:saveSetting(k, f)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(function() return type(sv) == "table" and type(sv.S) == "table" and okState(sv.S) end)
            if not ok or not good then st:delSetting("game"); dirty = true end
        end
        if dirty then st:flush() end
    end
    D.run{
        app = "oware", title = "Oware", color = K.rgb(0x8A, 0x5A, 0x2E), on_close = on_close, square = false,
        names = { "South", "North" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 30, 30 }, noise = 30,
        order = function(s, m)
            local _, cap = sow(s.pits, m[1], s.turn)
            return cap
        end,
        rules = "Oware (Abapa rules), the West African sowing game. Each player owns a row of six pits; each pit starts with 4 seeds (48 in all). You play the bottom row.\n\nOn your turn take all the seeds from one of your pits and sow them one by one into the following pits, counter-clockwise (to the right along your row, then right to left along the top). If a pit holds 12 or more seeds, the lap skips the pit you started from.\n\nCapture: if your last seed lands in an opponent's pit and makes 2 or 3 seeds there, you take them, and also the seeds of the pits just before it on their side that hold 2 or 3, going back until a pit doesn't.\n\nGrand slam: a move that would capture every seed on the other side is allowed, but takes nothing.\n\nFeed your opponent: if their side is empty you must play a move that gives them seeds. If you can't, the game ends and you take the seeds left on your side.\n\n25 seeds win; 24 each is a draw. If the game drags on (300 moves), each player takes the seeds on their own side.\n\nTap one of your pits to sow it.",
        new = function()
            local pits = {}
            for i = 1, 12 do pits[i] = 4 end
            return { pits = pits, store = { 0, 0 }, turn = 1, ply = 0 }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("Captured: South %d · North %d", s.store[1], s.store[2]) end,
        result_text = function(s, r)
            local st = (s.store[1] >= 25 or s.store[2] >= 25) and s.store or tally(s)
            return string.format("%s  %d–%d", r == 0 and "Draw" or (r == 1 and "South wins" or "North wins"), st[1], st[2])
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local pit, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.WHITE)
            -- the board
            K.rbox(bb, x + ox, y + oy, math.floor(pit * 7.8), pit * 3, WOOD, DARKW, 5, math.floor(pit / 2))
            -- stores at the ends: North's on the left, yours on the right
            local function store(cx, n, label)
                K.rbox(bb, x + cx - math.floor(pit * 0.36), y + oy + math.floor(pit * 0.3), math.floor(pit * 0.72), math.floor(pit * 2.4), HOLE, false, 0, math.floor(pit * 0.36))
                K.drawText(bb, tostring(n), math.floor(pit * 0.4), x + cx - pit, y + oy + math.floor(pit * 1.1), 2 * pit, math.floor(pit * 0.8), K.WHITE, true)
                K.drawText(bb, label, math.floor(pit * 0.22), x + cx - pit, y + oy + pit * 3 + 8, 2 * pit, math.floor(pit * 0.4), K.DARK, true)
            end
            store(ox + math.floor(pit * 0.45), s.store[2], "North")
            store(ox + math.floor(pit * 7.35), s.store[1], "South")
            K.drawText(bb, "Seeds travel → along the bottom row, ← along the top", math.floor(pit * 0.22), x, y + oy + pit * 3 + math.floor(pit * 0.6), w, math.floor(pit * 0.4), K.DARK)
            local last = ui.last
            local moves_now = {}
            for _, m in ipairs(moves(s)) do moves_now[m[1]] = true end
            for i = 1, 12 do
                local cx, cy = pitXY(i, pit, x + ox, y + oy)
                local r = math.floor(pit * 0.42)
                if last and not last.pass and last[1] == i then K.circle(bb, cx, cy, r + 7, K.C.purple, 5) end
                K.circle(bb, cx, cy, r, HOLE)
                local n = s.pits[i]
                -- up to 12 seeds drawn as dots; the count always shown
                local shown = math.min(n, 12)
                for k = 1, shown do
                    local a = (k - 1) / shown * 2 * math.pi
                    local rr = shown == 1 and 0 or math.floor(r * (k <= 6 and 0.55 or 0.3))
                    K.circle(bb, cx + math.floor(math.cos(a) * rr), cy + math.floor(math.sin(a) * rr), math.max(5, math.floor(pit * 0.07)), SEED)
                end
                local ty = i <= 6 and cy + r + 2 or cy - r - math.floor(pit * 0.34)
                K.drawText(bb, tostring(n), math.floor(pit * 0.26), cx - r, ty, 2 * r, math.floor(pit * 0.32), K.WHITE, true)
                if moves_now[i] then K.circle(bb, cx, cy, r + 3, K.C.green, 3) end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local pit, ox, oy = geom(w, h)
            local best, bd
            for i = 1, 12 do
                local cx, cy = pitXY(i, pit, ox, oy)
                local d = (tx - cx) ^ 2 + (ty - cy) ^ 2
                if d < (pit * 0.6) ^ 2 and (not bd or d < bd) then best, bd = i, d end
            end
            if not best then return end
            for _, m in ipairs(moves(s)) do if m[1] == best then return m end end
            return nil
        end,
    }
end
