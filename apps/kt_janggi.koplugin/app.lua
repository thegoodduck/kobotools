-- Janggi: Korean chess. Palaces with diagonals, elephants that stride three, cannons that must jump. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    local R, C = E.R, E.C
    local side, kind = E.side, E.kind
    local GEN, GUARD, ELE, HORSE, CHAR, CANNON, SOLD = E.GEN, E.GUARD, E.ELE, E.HORSE, E.CHAR, E.CANNON, E.SOLD
    local ZH = { { "楚", "士", "象", "馬", "車", "包", "卒" }, { "漢", "士", "象", "馬", "車", "包", "兵" } }
    local EN = { "G", "A", "E", "H", "R", "C", "S" }
    local SIZE = { 0.47, 0.34, 0.41, 0.41, 0.42, 0.41, 0.34 }
    local LAYS = { "msms", "smsm", "mssm", "smms" }
    local LAYNAMES = { "Horse Elephant · Horse Elephant", "Elephant Horse · Elephant Horse", "Horse Elephant · Elephant Horse", "Elephant Horse · Horse Elephant" }
    local PASS = { pass = true }
    local LIMIT = 200

    local cache = setmetatable({}, { __mode = "k" })
    local function moves(s)
        local ms = cache[s]
        if ms then return ms end
        ms = E.allMoves(s.b, s.turn)
        -- a pass: never out of check, and not straight after the other side passed (unless stuck)
        if not E.inCheck(s.b, s.turn) and (not s.passed or #ms == 0) then ms[#ms + 1] = PASS end
        cache[s] = ms
        return ms
    end
    local function eval(s)
        local e = 0
        for r = 1, R do for c = 1, C do
            local v = s.b[r][c]
            if v then
                local p, k = side(v), kind(v)
                local x = E.VAL[k]
                if k == SOLD then
                    local adv = p == 1 and (7 - r) or (r - 4)
                    x = x + adv * 12 + (E.palace(r, c) and 40 or 0)
                elseif k == HORSE or k == CHAR then
                    x = x + (4 - math.abs(c - 5)) * 5
                    local adv = p == 1 and (10 - r) or (r - 1)
                    x = x + adv * 3
                elseif k == CANNON then
                    x = x + (E.palace(r, c) and 20 or 0)
                end
                e = e + (p == 1 and x or -x)
            end
        end end
        return e - 150 -- Han's 1.5 points
    end
    local function geom(w, h)
        local cell = math.floor(math.min((w - 10) / C, (h - 10) / R))
        local ox, oy = math.floor((w - cell * C) / 2), math.floor((h - cell * R) / 2)
        return cell, ox, oy
    end
    local WOOD, LINE = K.rgb(0xF3, 0xD9, 0x9E), K.rgb(0x5A, 0x3C, 0x1E)
    local CREAM = K.rgb(0xFB, 0xF4, 0xE2)
    local SIDECOL = { K.rgb(0x10, 0x60, 0x40), K.C.red }
    local function octagon(cx, cy, rad)
        local p = {}
        for i = 0, 7 do
            local a = (i + 0.5) * math.pi / 4
            p[#p + 1] = cx + rad * math.cos(a); p[#p + 1] = cy + rad * math.sin(a)
        end
        return p
    end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okState(s)
        if not okn(s.turn, 1, 2) or not okn(s.ply, 0, 1e6) or type(s.b) ~= "table" then return false end
        if s.passed ~= nil and type(s.passed) ~= "boolean" then return false end
        for r = 1, E.R do
            if type(s.b[r]) ~= "table" then return false end
            for c, v in pairs(s.b[r]) do
                if not okn(c, 1, E.C) or not okn(v, 11, 27) or v % 10 < 1 or v % 10 > 7 then return false end
            end
        end
        return true
    end
    -- a damaged save is repaired before the duel engine reads it: settings out of range go back
    -- to their defaults, the score keeps its readable numbers, a damaged saved game is dropped for a new one
    do
        local st = K.settings("janggi")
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
        app = "janggi", title = "Janggi", color = K.rgb(0x10, 0x60, 0x40), on_close = on_close, square = false,
        names = { "Cho", "Han" }, ai = "ab", ai_time = { 0.5, 1.5, 4 }, ai_depth = { 2, 30, 30 }, noise = 70,
        options = {
            { key = "labels", label = "Pieces", choices = { "Hanja (楚 漢 車 包 …)", "Letters (G A E H R C S)" }, values = { "zh", "en" }, default = 1 },
            { key = "cho", label = "Cho's back row", choices = LAYNAMES, values = LAYS, default = 1 },
            { key = "han", label = "Han's back row", choices = LAYNAMES, values = LAYS, default = 1 },
        },
        order = function(s, m) if m.pass then return -1000 end return m.cap or 0 end,
        rules = "Capture the enemy general: put it in check so that it has no escape (checkmate). Cho (green, bottom) moves first; Han (red) gets 1.5 bonus points for moving second.\n\nPieces move along the lines, from point to point. There is no river. Inside each palace (the squares with the X) pieces may also follow the diagonal lines.\n\n• General 楚/漢 (G) and Advisors 士 (A): one step along any line, never leaving their palace.\n• Chariot 車 (R): any distance in a straight line, also along the palace diagonals.\n• Cannon 包 (C): must jump over exactly one piece to move or to capture. It can't jump over a cannon and can't capture a cannon. Along the palace diagonals too.\n• Horse 馬 (H): one step straight, then one diagonally outwards; blocked if the first point is taken.\n• Elephant 象 (E): one step straight, then two diagonally outwards; blocked if any point on the way is taken.\n• Soldier 卒/兵 (S): one step forward or sideways, never back. In the enemy palace also diagonally forward along the lines.\n\nYou may not leave your own general in check. Instead of moving you may pass: hold your general. (Not when in check, and not right after the other side passed.)\n\nAfter 200 moves the game ends on points: chariot 13, cannon 7, horse 5, elephant 3, advisor 3, soldier 2, plus 1.5 for Han.\n\nSetup… chooses each side's back row (horses and elephants may swap) and Hanja or letters.",
        new = function(opt)
            return { b = E.setup(opt.cho, opt.han), turn = 1, ply = 0 }
        end,
        moves = moves,
        play = function(s, m)
            if m.pass then return { b = s.b, turn = 3 - s.turn, ply = s.ply + 1, passed = true } end
            local b = D.copy(s.b)
            b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = nil
            return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
        end,
        over = function(s)
            if s.ply >= LIMIT then
                local p = E.points(s.b)
                return p[1] > p[2] and 1 or 2
            end
        end,
        eval = eval,
        status = function(s)
            local t = {}
            if s.passed then t[#t + 1] = (s.turn == 1 and "Han" or "Cho") .. " passed" end
            if E.inCheck(s.b, s.turn) then t[#t + 1] = "Check!" end
            if s.ply >= LIMIT - 20 then t[#t + 1] = string.format("%d moves to the points count", LIMIT - s.ply) end
            return table.concat(t, " · ")
        end,
        result_text = function(s, r, ctx)
            if s.ply >= LIMIT then
                local p = E.points(s.b)
                return string.format("Move limit: Cho %g – Han %g, %s", p[1], p[2], ctx.mode() == 3 and ({ "Cho", "Han" })[r] .. " wins" or (ctx.human(r) and "you win ★" or "the computer wins"))
            end
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cell, ox, oy = geom(w, h)
            local function pt(r, c) return x + ox + math.floor((c - 0.5) * cell), y + oy + math.floor((r - 0.5) * cell) end
            K.fill(bb, x, y, w, h, WOOD)
            local x1, y1 = pt(1, 1)
            local x9, y10 = pt(10, 9)
            for r = 1, R do local _, yy = pt(r, 1) K.fill(bb, x1, yy - 1, x9 - x1 + 1, 3, LINE) end
            for c = 1, C do local xx = pt(1, c) K.fill(bb, xx - 1, y1, 3, y10 - y1 + 1, LINE) end
            for _, pr in ipairs({ { 1, 3 }, { 8, 10 } }) do
                local ax, ay = pt(pr[1], 4)
                local bx, by = pt(pr[2], 6)
                K.line(bb, ax, ay, bx, by, 3, LINE)
                K.line(bb, bx, ay, ax, by, 3, LINE)
            end
            local zh = ctx.opt.labels ~= "en"
            local legal = {}
            if ui.sel then for _, m in ipairs(E.legalFrom(s.b, ui.sel[1], ui.sel[2])) do legal[m[3] * 16 + m[4]] = m.cap and true or false end end
            local chk = { E.inCheck(s.b, 1), E.inCheck(s.b, 2) }
            for r = 1, R do for c = 1, C do
                local cx, cy = pt(r, c)
                local v = s.b[r][c]
                local m = ui.last
                local lastSq = m and not m.pass and ((m[1] == r and m[2] == c) or (m[3] == r and m[4] == c))
                if lastSq and not v then K.circle(bb, cx, cy, math.floor(cell * 0.2), K.C.purple, 4) end
                if v then
                    local p, k = side(v), kind(v)
                    local col = SIDECOL[p]
                    local rad = math.floor(cell * SIZE[k])
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, cx, cy, rad + 9, K.C.yellow) end
                    K.poly(bb, octagon(cx + 3, cy + 4, rad), K.rgb(0x8C, 0x6A, 0x3C))
                    K.poly(bb, octagon(cx, cy, rad), lastSq and K.C.purple or col)
                    K.poly(bb, octagon(cx, cy, rad - (lastSq and 7 or 4)), CREAM)
                    local label = zh and ZH[p][k] or EN[k]
                    K.drawText(bb, label, math.floor(cell * (k == GEN and 0.5 or (SIZE[k] < 0.4 and 0.36 or 0.44))), cx - rad, cy - rad, 2 * rad, 2 * rad, col, true)
                    if k == GEN and chk[p] then K.circle(bb, cx, cy, rad + 6, K.C.orange, 5) end
                end
                local l = legal[r * 16 + c]
                if l ~= nil then
                    if l then D.mark(K, bb, cx, cy, math.floor(cell * 0.45), K.C.orange) else D.dot(K, bb, cx, cy, math.floor(cell * 0.14), K.C.green) end
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cell) + 1
            local r = math.floor((ty - oy) / cell) + 1
            if r < 1 or r > R or c < 1 or c > C then return end
            if ui.sel then
                for _, m in ipairs(E.legalFrom(s.b, ui.sel[1], ui.sel[2])) do
                    if m[3] == r and m[4] == c then return m end
                end
            end
            local v = s.b[r][c]
            if v and side(v) == s.turn then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
        hold = function(s, ui, tx, ty, w, h, ctx)
            local cell, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cell) + 1
            local r = math.floor((ty - oy) / cell) + 1
            if r < 1 or r > R or c < 1 or c > C then return end
            if s.b[r][c] == s.turn * 10 + GEN then
                for _, m in ipairs(moves(s)) do if m.pass then ui.sel = nil return m end end
                ctx.info(E.inCheck(s.b, s.turn) and "You can't pass while in check" or "You can't pass straight after the other side passed")
            end
        end,
    }
end
