-- Senet: the ancient Egyptian race game. Throwing sticks, swapping places, and the perilous House of Water.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    local NP, OFF = R.NP, R.OFF
    -- path square (1..30) -> row, column on the 3x10 board: along the top, back along the middle, along the bottom
    local function cell(q)
        if q <= 10 then return 1, q end
        if q <= 20 then return 2, 21 - q end
        return 3, q - 20
    end
    local MARK = { [15] = "☥", [26] = "☀", [27] = "≈", [28] = "III", [29] = "II", [30] = "I" }
    local COL = { K.C.blue, K.C.red }
    local function layout(w, h)
        local cs = math.floor(math.min(w / 10.4, h / 8.2))
        local ox = math.floor((w - cs * 10) / 2)
        local oy = math.floor(cs * 0.6)
        return { cs = cs, rh = math.floor(cs * 1.45), ox = ox, oy = oy }
    end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okState(s)
        if not okn(s.turn, 1, 2) or type(s.pos) ~= "table" or (s.roll ~= nil and not okn(s.roll, 1, 5)) then return false end
        if s.sticks ~= nil then
            if type(s.sticks) ~= "table" then return false end
            for i = 1, 4 do if not okn(s.sticks[i], 0, 1) then return false end end
        end
        for p = 1, 2 do
            if type(s.pos[p]) ~= "table" then return false end
            for i = 1, NP do if not okn(s.pos[p][i], 1, OFF) then return false end end
        end
        return true
    end
    -- a damaged save is repaired before the duel engine reads it: settings out of range go back
    -- to their defaults, the score keeps its readable numbers, a damaged saved game is dropped for a new one
    do
        local st = K.settings("senet")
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
        app = "senet", title = "Senet", color = K.rgb(0x9A, 0x6A, 0x20), on_close = on_close, square = false,
        names = { "Blue", "Red" }, ai = function(s, level) return R.ai(s, level) end, pass = R.pass, version = 1,
        rules = "Race your five pawns along the S-shaped path — along the top row, back along the middle, along the bottom — and off the board before your opponent.\n\nThe throwing sticks: count the white faces, 1 to 4; no white face counts 5. After a 1, 4 or 5 you throw again; a 2 or 3 ends your turn. If no pawn can move, the turn passes.\n\nYou can't land on your own pawn. Land on a lone enemy pawn and you swap places with it. Two enemy pawns side by side guard each other: you can't land on either. Three or more in a row form a wall you can't jump over.\n\nSpecial squares:\n☥ 15, House of Rebirth: where drowned pawns come back.\n☀ 26, House of Beauty: every pawn must stop here exactly before going further. From it, 5 bears the pawn off, and 1 to 4 move it on.\n≈ 27, House of Water: a pawn landing here drowns and goes back to 15 (or the nearest free square before it).\nIII, II, I (28 to 30): the pawn leaves with exactly 3, 2 or 1.\nPawns on 26, 28, 29 and 30 are safe.\n\nTap the pawn you want to move: the small dot shows where it will land.",
        new = R.new, moves = R.moves, play = R.play, over = R.over,
        status = function(s)
            local t = "threw " .. tostring(s.roll)
            if R.AGAIN[s.roll] then t = t .. " (throws again after)" end
            if #R.moves(s) == 0 then t = t .. " — no move" end
            if s.water then t = "splash! back to ☥ · " .. t end
            return t
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local L = layout(w, h)
            local cs = L.cs
            K.fill(bb, x, y, w, h, K.WHITE)
            local dest = {}
            local legal = {}
            if ctx.human(s.turn) and not ctx.thinking() then
                for _, m in ipairs(R.moves(s)) do legal[m[2]] = true; if m[3] < OFF then dest[m[3]] = true end end
            end
            -- the board
            K.fill(bb, x + L.ox - 8, y + L.oy - 8, cs * 10 + 16, L.rh * 3 + 16, K.C.brown)
            for q = 1, 30 do
                local r, c = cell(q)
                local ax, ay = x + L.ox + (c - 1) * cs, y + L.oy + (r - 1) * L.rh
                local bg = (q == 27) and K.rgb(0xB8, 0xD8, 0xF0) or (MARK[q] and K.rgb(0xF4, 0xE0, 0xA8) or K.C.lbrown)
                K.fill(bb, ax, ay, cs, L.rh, bg)
                K.border(bb, ax, ay, cs, L.rh, 2, K.C.brown)
                if MARK[q] then
                    K.drawText(bb, MARK[q], math.floor(cs * (#MARK[q] > 3 and 0.3 or 0.42)), ax, ay + cs * 0.05, cs, cs * 0.45, K.C.brown, true)
                end
                K.drawTextL(bb, tostring(q), math.floor(cs * 0.17), ax + 4, ay + L.rh - math.floor(cs * 0.22), K.rgb(0x90, 0x70, 0x40))
            end
            -- arrows at the turns of the path
            K.drawText(bb, "↓", math.floor(cs * 0.3), x + L.ox + 10 * cs, y + L.oy + L.rh * 0.7, cs * 0.4, cs * 0.6, K.C.brown, true)
            K.drawText(bb, "↓", math.floor(cs * 0.3), x + L.ox - cs * 0.4, y + L.oy + L.rh * 1.7, cs * 0.4, cs * 0.6, K.C.brown, true)
            -- pawns
            for p = 1, 2 do
                for i = 1, NP do
                    local q = s.pos[p][i]
                    if q >= 1 and q <= 30 then
                        local r, c = cell(q)
                        local cx, cy = x + L.ox + (c - 0.5) * cs, y + L.oy + (r - 1) * L.rh + L.rh * 0.6
                        D.stone(K, bb, cx, cy, cs * 0.3, COL[p])
                        if p == 2 then K.fill(bb, cx - cs * 0.08, cy - cs * 0.08, cs * 0.16, cs * 0.16, K.WHITE) end
                        if legal[q] and p == s.turn then D.mark(K, bb, cx, cy, cs * 0.4, K.C.yellow) end
                    end
                end
            end
            for q in pairs(dest) do
                local r, c = cell(q)
                K.circle(bb, x + L.ox + (c - 0.5) * cs, y + L.oy + (r - 1) * L.rh + cs * 0.2, cs * 0.09, K.C.orange)
            end
            local m = ui.last
            if m and not m.pass and m[3] and m[3] <= 30 then
                local q = m[3] == 27 and nil or m[3]
                if q then
                    local r, c = cell(q)
                    K.border(bb, x + L.ox + (c - 1) * cs + 3, y + L.oy + (r - 1) * L.rh + 3, cs - 6, L.rh - 6, 4, K.C.purple)
                end
            end
            -- borne off, and the sticks
            local by = y + L.oy + 3 * L.rh + cs * 0.5
            for p = 1, 2 do
                local home = 0
                for i = 1, NP do if s.pos[p][i] == OFF then home = home + 1 end end
                local tx = x + L.ox + (p - 1) * cs * 5
                K.drawTextL(bb, string.format("%s off: %d/5", ctx.name(p), home), math.floor(cs * 0.3), tx, by, COL[p], true)
                for k = 1, home do D.stone(K, bb, tx + cs * 0.25 + (k - 1) * cs * 0.55, by + cs * 0.75, cs * 0.2, COL[p]) end
            end
            local sy = by + cs * 1.3
            if s.sticks then
                for i = 1, 4 do
                    local sx = x + L.ox + (i - 1) * cs * 0.55
                    local white = s.sticks[i] == 1
                    K.rbox(bb, sx, sy, cs * 0.32, cs * 1.4, white and K.rgb(0xFA, 0xF4, 0xE4) or K.rgb(0x5A, 0x3A, 0x1A), K.C.brown, 3, 8)
                end
                K.drawTextL(bb, string.format("%s threw %d", ctx.name(s.turn), s.roll),
                    math.floor(cs * 0.32), x + L.ox + cs * 2.6, sy + cs * 0.45, COL[s.turn], true)
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local L = layout(w, h)
            local c = math.floor((tx - L.ox) / L.cs) + 1
            local r = math.floor((ty - L.oy) / L.rh) + 1
            local ms = R.moves(s)
            for _, m in ipairs(ms) do
                local mr, mc = cell(m[2])
                if mr == r and mc == c then return m end
            end
            for _, m in ipairs(ms) do
                if m[3] <= 30 then local mr, mc = cell(m[3]) if mr == r and mc == c then return m end end
            end
        end,
    }
end
