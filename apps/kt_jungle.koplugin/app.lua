-- Jungle: Chinese animal chess. Bigger animals eat smaller ones, the rat eats the elephant, lions leap rivers. Reach the enemy den.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local R, C = 9, 7
    local NAMES = { "Rat", "Cat", "Dog", "Wolf", "Leopard", "Tiger", "Lion", "Elephant" }
    local SHORT = { "Rat", "Cat", "Dog", "Wolf", "Leop", "Tiger", "Lion", "Eleph" }
    local VAL = { 5, 2, 3, 4, 6, 8, 9, 10 }
    local function water(r, c) return r >= 4 and r <= 6 and (c == 2 or c == 3 or c == 5 or c == 6) end
    local DEN = { { 9, 4 }, { 1, 4 } } -- den of player 1 (bottom) and player 2 (top)
    local function den(r, c) if r == 9 and c == 4 then return 1 elseif r == 1 and c == 4 then return 2 end end
    local function trap(r, c) -- owner of the trap
        if (r == 9 and (c == 3 or c == 5)) or (r == 8 and c == 4) then return 1 end
        if (r == 1 and (c == 3 or c == 5)) or (r == 2 and c == 4) then return 2 end
    end
    local function owner(v) return v and math.floor(v / 10) end
    local function rank(v) return v % 10 end
    -- can attacker a (at ar,ac) take defender d (at dr,dc)?
    local function canTake(a, ar, ac, d, dr, dc)
        local pa, pd = owner(a), owner(d)
        if pa == pd then return false end
        if water(ar, ac) ~= water(dr, dc) then return false end -- rat can't attack between land and water
        if trap(dr, dc) == pa then return true end
        local ra, rd = rank(a), rank(d)
        if ra == 1 and rd == 8 then return true end
        if ra == 8 and rd == 1 then return false end
        return ra >= rd
    end
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local function pieceMoves(b, r, c, out)
        local v = b[r][c]
        local p, rk = owner(v), rank(v)
        for _, d in ipairs(ORTH) do
            local tr, tc = r + d[1], c + d[2]
            if tr >= 1 and tr <= R and tc >= 1 and tc <= C and den(tr, tc) ~= p then
                local ok = true
                if water(tr, tc) and rk ~= 1 then
                    ok = false
                    if rk == 6 or rk == 7 then -- leap over the river if no rat swims in the way
                        local rr, cc, blocked = tr, tc, false
                        while water(rr, cc) do if b[rr][cc] then blocked = true end rr, cc = rr + d[1], cc + d[2] end
                        if not blocked then tr, tc, ok = rr, cc, true end
                    end
                end
                if ok then
                    local t = b[tr][tc]
                    if not t then out[#out + 1] = { r, c, tr, tc }
                    elseif canTake(v, r, c, t, tr, tc) then out[#out + 1] = { r, c, tr, tc, cap = VAL[rank(t)] } end
                end
            end
        end
        return out
    end
    local function moves(s)
        local out = {}
        for r = 1, R do for c = 1, C do local v = s.b[r][c] if v and owner(v) == s.turn then pieceMoves(s.b, r, c, out) end end end
        return out
    end
    local function over(s)
        if s.b[1][4] then return 1 end
        if s.b[9][4] then return 2 end
        local n = { 0, 0 }
        for r = 1, R do for c = 1, C do local v = s.b[r][c] if v then n[owner(v)] = n[owner(v)] + 1 end end end
        if n[1] == 0 then return 2 elseif n[2] == 0 then return 1 end
        if s.ply >= 400 then return 0 end
    end
    local function eval(s)
        local e = 0
        for r = 1, R do for c = 1, C do local v = s.b[r][c] if v then
            local p, rk = owner(v), rank(v)
            local tr = p == 1 and 1 or 9
            local dist = math.abs(r - tr) + math.abs(c - 4)
            local x = VAL[rk] * 10 + (12 - dist) * (rk >= 5 and 0.6 or 0.3)
            if trap(r, c) and trap(r, c) ~= p then x = x + 4 end
            e = e + (p == 1 and x or -x)
        end end end
        return e
    end
    local COL = { K.C.blue, K.C.red }
    local function okState(s)
        if type(s) ~= "table" or type(s.b) ~= "table" or (s.turn ~= 1 and s.turn ~= 2) or type(s.ply) ~= "number" then return false end
        for r = 1, R do
            if type(s.b[r]) ~= "table" then return false end
            for c = 1, C do local v = s.b[r][c] if v ~= nil and not (type(v) == "number" and owner(v) >= 1 and owner(v) <= 2 and VAL[rank(v)]) then return false end end
        end
        return true
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("jungle")
        for _, k in ipairs{ "mode", "level" } do local v = st:readSetting(k) if v ~= nil and v ~= 1 and v ~= 2 and v ~= 3 then st:delSetting(k) end end
        for _, k in ipairs{ "score_cpu", "score_2p" } do
            local sc = st:readSetting(k)
            if sc ~= nil then
                if type(sc) ~= "table" then sc = {} end
                for i = 1, 3 do if type(sc[i]) ~= "number" or sc[i] < 0 then sc[i] = 0 end end
                st:saveSetting(k, sc)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(okState, type(sv) == "table" and sv.S)
            if not (ok and good) then st:delSetting("game") end
        end
        pcall(st.flush, st)
    end
    D.run{
        app = "jungle", title = "Jungle", color = K.C.green, on_close = on_close, square = false,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 4, 30 }, noise = 25,
        order = function(s, m) return m.cap or 0 end,
        rules = "Get any animal into the enemy den (the ⌂ square in the middle of their back row) — or eat all their animals. Blue starts at the bottom.\n\nAnimals move one square up, down or sideways. A bigger animal eats an equal or smaller one: Elephant 8 › Lion 7 › Tiger 6 › Leopard 5 › Wolf 4 › Dog 3 › Cat 2 › Rat 1. But the little Rat eats the Elephant, and the Elephant can't eat the Rat.\n\nRiver: only the Rat can swim. A rat in the water can't attack (or be attacked from) the land. Lions and Tigers leap straight across the river — unless a rat is swimming in the way.\n\nTraps (✕ around each den): an enemy animal standing in YOUR trap loses all its strength — anything can eat it. You can't enter your own den.\n\nTap an animal, then tap where it goes.",
        new = function()
            local b = D.grid(R, C, nil)
            local P2 = { { 1, 1, 7 }, { 1, 7, 6 }, { 2, 2, 3 }, { 2, 6, 2 }, { 3, 1, 1 }, { 3, 3, 5 }, { 3, 5, 4 }, { 3, 7, 8 } }
            for _, t in ipairs(P2) do
                b[t[1]][t[2]] = 20 + t[3]
                b[R + 1 - t[1]][C + 1 - t[2]] = 10 + t[3]
            end
            return { b = b, turn = 1, ply = 0 }
        end,
        moves = moves,
        play = function(s, m)
            local b = D.copy(s.b)
            b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = nil
            return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
        end,
        over = over, eval = eval,
        paint = function(bb, x, y, w, h, s, ui)
            local gr = K.grid(w, h, R, C)
            local cs = gr.cell
            local legal = {}
            if ui.sel then for _, m in ipairs(pieceMoves(s.b, ui.sel[1], ui.sel[2], {})) do legal[m[3] * 16 + m[4]] = m.cap and true or false end end
            for r = 1, R do for c = 1, C do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
                local bg = K.C.lgreen
                if water(r, c) then bg = K.C.sky elseif trap(r, c) then bg = K.C.lbrown elseif den(r, c) then bg = K.C.lyellow end
                K.fill(bb, ax, ay, cs, cs, bg)
                K.border(bb, ax, ay, cs, cs, 1, K.GRAY)
                if water(r, c) then K.drawText(bb, "≈", math.floor(cs * 0.4), ax, ay + cs * 0.55, cs, cs * 0.4, K.C.blue) end
                if trap(r, c) then K.drawText(bb, "✕", math.floor(cs * 0.5), ax, ay, cs, cs, K.C.brown) end
                if den(r, c) then K.drawText(bb, "⌂", math.floor(cs * 0.6), ax, ay, cs, cs, COL[den(r, c)], true) end
                local v = s.b[r][c]
                local cx, cy = ax + cs / 2, ay + cs / 2
                if v then
                    local p, rk = owner(v), rank(v)
                    D.stone(K, bb, cx, cy, cs * 0.45, COL[p])
                    K.drawText(bb, tostring(rk), math.floor(cs * 0.42), ax, ay + cs * 0.06, cs, cs * 0.5, K.WHITE, true)
                    K.drawText(bb, SHORT[rk], math.floor(cs * 0.2), ax, ay + cs * 0.52, cs, cs * 0.3, K.WHITE, true)
                end
                local l = legal[r * 16 + c]
                if l ~= nil then if l then D.mark(K, bb, cx, cy, cs * 0.47, K.C.orange) else D.dot(K, bb, cx, cy, cs * 0.14, K.C.yellow) end end
                local m = ui.last
                if m and not m.pass and ((m[1] == r and m[2] == c) or (m[3] == r and m[4] == c)) then K.border(bb, ax + 2, ay + 2, cs - 4, cs - 4, 4, K.C.purple) end
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.border(bb, ax + 2, ay + 2, cs - 4, cs - 4, 7, K.C.yellow) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local r, c = K.grid(w, h, R, C).hit(tx, ty)
            if not r then return end
            local v = s.b[r][c]
            if ui.sel then
                for _, m in ipairs(pieceMoves(s.b, ui.sel[1], ui.sel[2], {})) do
                    if m[3] == r and m[4] == c then return m end
                end
            end
            if v and owner(v) == s.turn then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
    }
end
