-- Racetrack: the classic graph-paper racing game. Steer by changing your speed one notch per turn; brake too late and you spin off.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local GW, GH = 26, 28
    local CX, CY = GW / 2, GH / 2
    local AX, AY = GW / 2 - 0.4, GH / 2 - 0.4
    local TWO_PI = 2 * math.pi
    local sin, atan2, sqrt = math.sin, math.atan2, math.sqrt
    local function onTrack(t, x, y)
        local dx, dy = (x - CX) / AX, (y - CY) / AY
        local th = atan2(dy, dx)
        local rho = sqrt(dx * dx + dy * dy)
        local outer = 1 - t.a1 * (1 + sin(2 * th + t.p1)) / 2 - t.a2 * (1 + sin(3 * th + t.p2)) / 2
        local inner = outer - t.w - t.a3 * (1 + sin(2 * th + t.p3)) / 2
        return rho >= inner and rho <= outer
    end
    local function segOK(t, x0, y0, x1, y1)
        local n = math.max(math.abs(x1 - x0), math.abs(y1 - y0)) * 3
        if n == 0 then return onTrack(t, x0, y0) end
        for i = 1, n do
            local f = i / n
            if not onTrack(t, x0 + (x1 - x0) * f, y0 + (y1 - y0) * f) then return false end
        end
        return true
    end
    local function dth(x0, y0, x1, y1)
        local a = atan2((y1 - CY) / AY, (x1 - CX) / AX) - atan2((y0 - CY) / AY, (x0 - CX) / AX)
        if a > math.pi then a = a - TWO_PI elseif a <= -math.pi then a = a + TWO_PI end
        return a
    end
    local function newTrack()
        return { a1 = 0.04 + math.random() * 0.16, a2 = math.random() * 0.12, a3 = math.random() * 0.1,
            p1 = math.random() * TWO_PI, p2 = math.random() * TWO_PI, p3 = math.random() * TWO_PI, w = 0.34 }
    end
    -- the 9 choices: accelerate by (ax, ay) in {-1,0,1}^2
    local function moves(s)
        local me, op = s.cars[s.turn], s.cars[3 - s.turn]
        local out = {}
        for ay = -1, 1 do for ax = -1, 1 do
            local vx, vy = me.vx + ax, me.vy + ay
            local nx, ny = me.x + vx, me.y + vy
            if not (nx == op.x and ny == op.y and not op.done) or (vx == 0 and vy == 0) then
                out[#out + 1] = { ax, ay, crash = not segOK(s.t, me.x, me.y, nx, ny) or nil }
            end
        end end
        return out
    end
    local function play(s, m)
        local n = { t = s.t, turn = 3 - s.turn, cars = { s.cars[1], s.cars[2] }, after = s.after }
        local me = s.cars[s.turn]
        local c = { x = me.x, y = me.y, vx = me.vx + m[1], vy = me.vy + m[2], th = me.th, crashes = me.crashes, done = me.done, trail = {} }
        for i, p in ipairs(me.trail) do c.trail[i] = p end
        local nx, ny = c.x + c.vx, c.y + c.vy
        if m.crash then
            c.vx, c.vy, c.crashes = 0, 0, c.crashes + 1
        else
            c.th = c.th + dth(c.x, c.y, nx, ny)
            c.x, c.y = nx, ny
            if c.th >= TWO_PI then c.done = true end
        end
        c.trail[#c.trail + 1] = { c.x, c.y }
        n.cars[s.turn] = c
        if s.turn == 2 and s.cars[1].done then n.after = true end
        return n
    end
    local function over(s)
        local a, b = s.cars[1].done, s.cars[2].done
        if b and not a then return 2 end
        if a and s.after then return b and 0 or 1 end
    end
    -- AI: look ahead over its own accelerations; the leaf must still be able to brake
    local function canBrake(t, x, y, vx, vy)
        for _ = 1, 5 do
            if vx == 0 and vy == 0 then return true end
            vx = vx - (vx > 0 and 1 or (vx < 0 and -1 or 0))
            vy = vy - (vy > 0 and 1 or (vy < 0 and -1 or 0))
            if not segOK(t, x, y, x + vx, y + vy) then return false end
            x, y = x + vx, y + vy
        end
        return true
    end
    local function search(t, x, y, vx, vy, th, d, ox, oy, first)
        local best = -1e9
        for ay = -1, 1 do for ax = -1, 1 do
            local nvx, nvy = vx + ax, vy + ay
            local nx, ny = x + nvx, y + nvy
            local v
            if first and nx == ox and ny == oy and not (nvx == 0 and nvy == 0) then v = -1e9
            elseif not segOK(t, x, y, nx, ny) then v = th - 3 - d
            else
                local nth = th + dth(x, y, nx, ny)
                if nth >= TWO_PI then v = 100 + d * 10 - math.abs(nvx) * 0.01
                elseif d <= 1 then v = nth + (canBrake(t, nx, ny, nvx, nvy) and 0 or -2.5)
                else v = search(t, nx, ny, nvx, nvy, nth, d - 1, ox, oy, false) end
            end
            if v > best then best = v end
        end end
        return best
    end
    local function ai(s, level)
        local me, op = s.cars[s.turn], s.cars[3 - s.turn]
        local depth = ({ 1, 3, 4 })[level]
        local ms = moves(s)
        local best, bv = nil, -math.huge
        for _, m in ipairs(ms) do
            local vx, vy = me.vx + m[1], me.vy + m[2]
            local nx, ny = me.x + vx, me.y + vy
            local v
            if m.crash then v = me.th - 3 - depth
            else
                local nth = me.th + dth(me.x, me.y, nx, ny)
                if nth >= TWO_PI then v = 1000
                elseif depth <= 1 then v = nth + (canBrake(s.t, nx, ny, vx, vy) and 0 or -2.5)
                else v = search(s.t, nx, ny, vx, vy, nth, depth - 1, op.x, op.y, false) end
            end
            if level == 1 then v = v + math.random() * 0.5 end
            if v > bv then bv, best = v, m end
        end
        return best
    end
    local onCache = {}
    local function trackKey(t) return string.format("%.4f%.4f%.4f%.4f", t.a1, t.a2, t.p1, t.p3) end
    local function onGrid(t)
        local k = trackKey(t)
        if not onCache[k] then
            local g = {}
            for y = 0, GH do g[y] = {} for x = 0, GW do g[y][x] = onTrack(t, x, y) end end
            onCache = { [k] = g }
        end
        return onCache[k]
    end
    local COL = { K.C.blue, K.C.red }
    local function geom(w, h)
        local cs = math.floor(math.min(w / (GW + 1), h / (GH + 1)))
        return cs, math.floor((w - cs * GW) / 2), math.floor((h - cs * GH) / 2)
    end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okf(v) return type(v) == "number" and v == v and v > -1e9 and v < 1e9 end
    local function okState(s)
        if not okn(s.turn, 1, 2) or type(s.t) ~= "table" or type(s.cars) ~= "table" then return false end
        if s.after ~= nil and type(s.after) ~= "boolean" then return false end
        for _, k in ipairs({ "a1", "a2", "a3", "p1", "p2", "p3", "w" }) do if not okf(s.t[k]) then return false end end
        for p = 1, 2 do
            local c = s.cars[p]
            if type(c) ~= "table" or not okn(c.x, -GW, 2 * GW) or not okn(c.y, -GH, 2 * GH) or not okn(c.vx, -GW, GW) or not okn(c.vy, -GH, GH)
                or not okf(c.th) or not okn(c.crashes, 0, 1e6) or (c.done ~= nil and type(c.done) ~= "boolean") or type(c.trail) ~= "table" then return false end
            for _, q in ipairs(c.trail) do if type(q) ~= "table" or not okf(q[1]) or not okf(q[2]) then return false end end
        end
        return true
    end
    -- a damaged save is repaired before the duel engine reads it: settings out of range go back
    -- to their defaults, the score keeps its readable numbers, a damaged saved game is dropped for a new one
    do
        local st = K.settings("racetrack")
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
        app = "racetrack", title = "Racetrack", color = K.C.teal, on_close = on_close, square = false,
        names = { "Blue", "Red" }, ai = ai, version = 1,
        rules = "Race one lap clockwise from the chequered line.\n\nYour car keeps its speed: each turn it moves by the same step as last turn, and you may change that step by at most one square in each direction. The nine dots show where you can go.\n\nRed ✕ dots leave the track: choosing one spins you off — you stay put and your speed drops to zero. You can't land on the other car.\n\nBlue moves first, so if Blue crosses the line Red still gets one last move to finish too (that's a draw).\n\nTap a dot to pick it, tap it again to drive. A new track is generated every game.",
        new = function()
            local t, xs
            local y = CY - 1
            repeat
                t, xs = newTrack(), {}
                for x = GW, math.ceil(CX), -1 do if onTrack(t, x, y) and onTrack(t, x, y + 1) then xs[#xs + 1] = x end end
            until #xs >= 3
            local a, b = xs[2], xs[#xs - 1]
            local function car(x)
                return { x = x, y = y, vx = 0, vy = 0, th = atan2((y - CY) / AY, (x - CX) / AX), crashes = 0, trail = { { x, y } } }
            end
            return { t = t, turn = 1, cars = { car(a), car(b) } }
        end,
        moves = moves, play = play, over = over,
        status = function(s)
            local c = s.cars[s.turn]
            return string.format("lap %d%% · speed %d", math.floor(math.max(0, c.th) / TWO_PI * 100), math.floor(sqrt(c.vx ^ 2 + c.vy ^ 2) + 0.5))
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cs, ox, oy = geom(w, h)
            local g = onGrid(s.t)
            local function P(px, py) return x + ox + px * cs, y + oy + py * cs end
            K.fill(bb, x, y, w, h, K.C.lgreen)
            for py = 0, GH do for px = 0, GW do
                if g[py][px] then local sx, sy = P(px, py) K.fill(bb, sx - cs / 2, sy - cs / 2, cs, cs, K.WHITE) end
            end end
            for py = 0, GH do for px = 0, GW do
                if g[py][px] then local sx, sy = P(px, py) K.fill(bb, sx - 1, sy - 1, 3, 3, K.GRAY) end
            end end
            -- chequered finish line along the right half of the middle row
            for px = math.ceil(CX), GW do
                if g[CY] and g[CY][px] then
                    local sx, sy = P(px, CY)
                    for k = 0, 3 do K.fill(bb, sx - cs / 2 + k * cs / 4, sy - 3 + ((k % 2) * 0), cs / 4, 6, k % 2 == 0 and K.BLACK or K.WHITE) end
                end
            end
            for p = 1, 2 do
                local tr = s.cars[p].trail
                for i = 2, #tr do
                    local x0, y0 = P(tr[i - 1][1], tr[i - 1][2])
                    local x1, y1 = P(tr[i][1], tr[i][2])
                    K.line(bb, x0, y0, x1, y1, 4, COL[p])
                end
                for i = 1, #tr - 1 do local sx, sy = P(tr[i][1], tr[i][2]) K.circle(bb, sx, sy, 5, COL[p]) end
            end
            for p = 1, 2 do
                local c = s.cars[p]
                local sx, sy = P(c.x, c.y)
                D.stone(K, bb, sx, sy, cs * 0.45, COL[p])
                if p == s.turn then K.circle(bb, sx, sy, cs * 0.6, K.C.yellow, 4) end
            end
            if ctx.human(s.turn) and not ctx.thinking() then
                local me = s.cars[s.turn]
                for i, m in ipairs(moves(s)) do
                    local nx, ny = me.x + me.vx + m[1], me.y + me.vy + m[2]
                    local sx, sy = P(nx, ny)
                    if ui.pick == i then
                        local cx, cy = P(me.x, me.y)
                        K.line(bb, cx, cy, sx, sy, 3, m.crash and K.C.red or K.C.green)
                        K.circle(bb, sx, sy, cs * 0.45, K.C.yellow, 6)
                    end
                    if m.crash then K.drawText(bb, "✕", math.floor(cs * 0.6), sx - cs / 2, sy - cs / 2, cs, cs, K.C.red, true)
                    else D.stone(K, bb, sx, sy, cs * 0.24, K.C.green) end
                end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h)
            local me = s.cars[s.turn]
            local bi, bd = nil, (cs * 0.8) ^ 2
            local ms = moves(s)
            for i, m in ipairs(ms) do
                local sx, sy = ox + (me.x + me.vx + m[1]) * cs, oy + (me.y + me.vy + m[2]) * cs
                local d = (sx - tx) ^ 2 + (sy - ty) ^ 2
                if d < bd then bd, bi = d, i end
            end
            if not bi then ui.pick = nil return true end
            if ui.pick == bi then return ms[bi] end
            ui.pick = bi
            return true
        end,
        result_text = function(s, r, ctx)
            if r == 0 then return "Photo finish — a draw!" end
            local who = ctx.mode() == 3 and ({ "Blue", "Red" })[r] .. " wins" or (ctx.human(r) and "You win" or "The computer wins")
            return string.format("%s in %d moves! ★", who, #s.cars[r].trail - 1)
        end,
    }
end
