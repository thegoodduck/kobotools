-- Ludo: The classic race board game in colour for 2-4 players or computers
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local TRACK = {}
    do
        local function add(c, r) TRACK[#TRACK + 1] = { c, r } end
        for c = 1, 5 do add(c, 6) end
        for r = 5, 0, -1 do add(6, r) end
        add(7, 0)
        for r = 0, 5 do add(8, r) end
        for c = 9, 14 do add(c, 6) end
        add(14, 7)
        for c = 14, 9, -1 do add(c, 8) end
        for r = 9, 14 do add(8, r) end
        add(7, 14)
        for r = 14, 9, -1 do add(6, r) end
        for c = 5, 0, -1 do add(c, 8) end
        add(0, 7); add(0, 6)
    end
    local ENTRY = { 0, 13, 26, 39 }
    local SAFE = { [0] = true, [13] = true, [26] = true, [39] = true, [8] = true, [21] = true, [34] = true, [47] = true }
    local HOMECOL = { function(k) return k, 7 end, function(k) return 7, k end, function(k) return 14 - k, 7 end, function(k) return 7, 14 - k end }
    local BASES = { { 0, 0 }, { 9, 0 }, { 9, 9 }, { 0, 9 } }
    local COLS = { K.C.red, K.C.green, K.C.yellow, K.C.blue }
    local LCOLS = { K.C.lred, K.C.lgreen, K.C.lyellow, K.C.lblue }
    local NAMES = { "Red", "Green", "Yellow", "Blue" }
    local players, tok, turn, die, rolled, msg, G
    local function setup(n, cpu)
        players, tok = {}, {}
        for p = 1, 4 do tok[p] = { -1, -1, -1, -1 }; players[p] = { on = p <= n or (n == 2 and p == 3), cpu = cpu and p ~= 1 } end
        if n == 2 then players[2].on = false; players[4].on = false; players[3].on = true end
        turn, die, rolled, msg = 1, nil, false, "Red to roll"
    end
    local function abs(p, t) local v = tok[p][t]; if v < 0 or v > 50 then return nil end return (ENTRY[p] + v) % 52 end
    local function canMove(p, t, d)
        local v = tok[p][t]
        if v == 56 then return false end
        if v < 0 then return d == 6 end
        return v + d <= 56
    end
    local function moves(p, d) local m = {} for t = 1, 4 do if canMove(p, t, d) then m[#m + 1] = t end end return m end
    local function cellOf(p, t)
        local v = tok[p][t]
        if v < 0 then local b = BASES[p]; return b[1] + 1.5 + ((t - 1) % 2) * 3, b[2] + 1.5 + math.floor((t - 1) / 2) * 3 end
        if v <= 50 then local c = TRACK[(ENTRY[p] + v) % 52 + 1]; return c[1] + 0.5, c[2] + 0.5 end
        if v < 56 then local c, r = HOMECOL[p](v - 50); return c + 0.5, r + 0.5 end
        return 7.5, 7.5
    end
    local nextTurn, cpuGo
    local function doMove(p, t)
        local d = die
        local v = tok[p][t]
        tok[p][t] = v < 0 and 0 or v + d
        local a = abs(p, t)
        local captured = false
        if a and not SAFE[a] then
            for q = 1, 4 do if q ~= p and players[q].on then for u = 1, 4 do if abs(q, u) == a then tok[q][u] = -1; captured = true end end end end
        end
        local done = 0 for u = 1, 4 do if tok[p][u] == 56 then done = done + 1 end end
        if done == 4 then K.info(NAMES[p] .. " wins!", 6); msg = NAMES[p] .. " wins! Tap New"; turn = 0; G.redraw(true) return end
        msg = NAMES[p] .. (captured and " captures!" or " moves")
        if d == 6 or captured then rolled = false; die = nil; msg = msg .. " — roll again" else nextTurn() end
        G.redraw()
        if turn > 0 and players[turn].cpu then require("ui/uimanager"):scheduleIn(1, cpuGo) end
    end
    nextTurn = function()
        repeat turn = turn % 4 + 1 until players[turn].on
        rolled, die = false, nil
    end
    local function roll()
        die = math.random(6)
        rolled = true
        local m = moves(turn, die)
        if #m == 0 then
            msg = NAMES[turn] .. " rolled " .. die .. " — no move"
            nextTurn(); G.redraw()
            if players[turn].cpu then require("ui/uimanager"):scheduleIn(1, cpuGo) end
            return
        end
        msg = NAMES[turn] .. " rolled " .. die .. (players[turn].cpu and "" or " — tap a token")
        G.redraw()
    end
    cpuGo = function()
        if turn == 0 or not players[turn].cpu then return end
        if not rolled then roll(); if not rolled or not players[turn].cpu then return end end
        local m = moves(turn, die)
        if #m == 0 then return end
        local best, bs
        for _, t in ipairs(m) do
            local v = tok[turn][t]
            local sc = v
            if v < 0 then sc = sc + 30 end
            if v >= 0 and v + die == 56 then sc = sc + 100 end
            local nv = v < 0 and 0 or v + die
            if nv <= 50 then
                local a = (ENTRY[turn] + nv) % 52
                if SAFE[a] then sc = sc + 10 end
                for q = 1, 4 do if q ~= turn and players[q].on then for u = 1, 4 do if abs(q, u) == a and not SAFE[a] then sc = sc + 50 end end end end
            end
            if not bs or sc > bs then best, bs = t, sc end
        end
        require("ui/uimanager"):scheduleIn(0.8, function() doMove(turn, best) end)
    end
    local function paint(bb, x, y, w, h)
        local cs = math.floor(math.min(w, h - 160) / 15)
        local ox, oy = x + math.floor((w - 15 * cs) / 2), y
        K.fill(bb, ox, oy, 15 * cs, 15 * cs, K.WHITE)
        for p = 1, 4 do
            local b = BASES[p]
            K.fill(bb, ox + b[1] * cs, oy + b[2] * cs, 6 * cs, 6 * cs, COLS[p])
            K.fill(bb, ox + (b[1] + 1) * cs, oy + (b[2] + 1) * cs, 4 * cs, 4 * cs, K.WHITE)
            for k = 1, 5 do local c, r = HOMECOL[p](k); K.fill(bb, ox + c * cs, oy + r * cs, cs, cs, COLS[p]) end
            local e = TRACK[ENTRY[p] + 1]
            K.fill(bb, ox + e[1] * cs, oy + e[2] * cs, cs, cs, LCOLS[p])
        end
        for i, c in ipairs(TRACK) do
            K.border(bb, ox + c[1] * cs, oy + c[2] * cs, cs, cs, 1, K.GRAY)
            if SAFE[i - 1] and (i - 1) % 13 == 8 then K.drawText(bb, "★", math.floor(cs * 0.7), ox + c[1] * cs, oy + c[2] * cs, cs, cs, K.GRAY) end
        end
        K.poly(bb, { ox + 6 * cs, oy + 6 * cs, ox + 9 * cs, oy + 6 * cs, ox + 7.5 * cs, oy + 7.5 * cs }, COLS[2])
        K.poly(bb, { ox + 9 * cs, oy + 6 * cs, ox + 9 * cs, oy + 9 * cs, ox + 7.5 * cs, oy + 7.5 * cs }, COLS[3])
        K.poly(bb, { ox + 6 * cs, oy + 9 * cs, ox + 9 * cs, oy + 9 * cs, ox + 7.5 * cs, oy + 7.5 * cs }, COLS[4])
        K.poly(bb, { ox + 6 * cs, oy + 6 * cs, ox + 6 * cs, oy + 9 * cs, ox + 7.5 * cs, oy + 7.5 * cs }, COLS[1])
        local movable = {}
        if turn > 0 and rolled and die and not players[turn].cpu then for _, t in ipairs(moves(turn, die)) do movable[t] = true end end
        for p = 1, 4 do if players[p].on then for t = 1, 4 do
            local cx, cy = cellOf(p, t)
            local off = (tok[p][t] == 56) and ((p - 2.5) * 0.25) or 0
            K.disc(bb, ox + (cx + off) * cs, oy + cy * cs, cs * 0.36, COLS[p], (p == turn and movable[t]) and K.BLACK or K.DARK, (p == turn and movable[t]) and 6 or 2)
        end end end
        local by = oy + 15 * cs + 10
        if die then
            K.rbox(bb, x + w / 2 - 50, by, 100, 100, K.WHITE, turn > 0 and COLS[turn] or K.BLACK, 5, 16)
            K.drawText(bb, die, 60, x + w / 2 - 50, by, 100, 100, K.BLACK, true)
        end
        K.drawText(bb, msg or "", 26, x, by + 104, w, 36, K.BLACK)
    end
    local function tap(tx, ty)
        if turn == 0 or players[turn].cpu or not rolled then return end
        local cs = math.floor(math.min(G.bw, G.bh - 160) / 15)
        local ox = math.floor((G.bw - 15 * cs) / 2)
        for _, t in ipairs(moves(turn, die)) do
            local cx, cy = cellOf(turn, t)
            if math.abs(tx - (ox + cx * cs)) < cs * 0.7 and math.abs(ty - cy * cs) < cs * 0.7 then doMove(turn, t) return end
        end
    end
    setup(2, true)
    G = K.game{ keep = { app = "ludo",
        get = function() if turn == 0 then return nil end if players[turn].cpu then return false end return { players = players, tok = tok, turn = turn, die = die, rolled = rolled, msg = msg } end,
        set = function(t)
            -- a damaged saved game is checked whole before use (ktkit then starts a new one)
            local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
            if type(t.players) ~= "table" or #t.players ~= 4 or type(t.tok) ~= "table" or #t.tok ~= 4 or not okn(t.turn, 1, 4) then return false end
            for p = 1, 4 do
                local pl, tk = t.players[p], t.tok[p]
                if type(pl) ~= "table" or type(pl.on) ~= "boolean" or (pl.cpu ~= nil and type(pl.cpu) ~= "boolean") or type(tk) ~= "table" then return false end
                for u = 1, 4 do if not okn(tk[u], -1, 56) then return false end end
            end
            if not t.players[t.turn].on or t.players[t.turn].cpu then return false end
            if (t.die ~= nil and not okn(t.die, 1, 6)) or (t.rolled == true and t.die == nil) or (t.msg ~= nil and type(t.msg) ~= "string") then return false end
            players, tok, turn, die, rolled, msg = t.players, t.tok, t.turn, t.die, t.rolled == true, t.msg
        end },
        title = "Ludo", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Roll", bg = K.C.lyellow, callback = function() if turn > 0 and not players[turn].cpu and not rolled then roll() end end },
          { text = "New game", callback = function() K.choose("Players", { "You vs 1 computer", "You vs 3 computers", "2 players", "4 players" }, function(i)
                if i == 1 then setup(2, true) elseif i == 2 then setup(4, true) elseif i == 3 then setup(2, false) else setup(4, false) end
                G.redraw(true) end) end },
          { text = "Rules", callback = function() K.viewer("Ludo", "Roll a 6 to bring a token out of your base onto your coloured start square. Move tokens clockwise by the roll; after a full lap they enter your coloured home column and must reach the centre with an exact roll. Landing on an opponent sends it back to base — except on start squares and stars, which are safe. A 6 or a capture gives another roll. First to bring all four home wins.") end } } } }
    G.set("You are Red"); G.show()
end
