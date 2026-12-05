-- Cannon Duel: Turn-based artillery vs the computer: set angle and power, mind the wind
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.cannon = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local ground, me, cpu, wind, angle, power, turn, trail, msg, score, G
    score = { 0, 0 }
    local function newRound()
        ground = {}
        local hgt = H * 0.7
        local seg = 20
        for i = 0, math.ceil(W / seg) do hgt = K.clamp(hgt + math.random(-30, 30), H * 0.45, H * 0.9); ground[i] = hgt end
        me = { x = 80 + math.random(0, 80) }
        cpu = { x = W - 80 - math.random(0, 80) }
        local function gy(x) return ground[math.floor(x / seg)] end
        me.y, cpu.y = gy(me.x), gy(cpu.x)
        wind = math.random(-30, 30) / 10
        angle, power, turn, trail, msg = 45, 60, 1, {}, "Your shot"
    end
    local function groundAt(x) local i = math.floor(x / 20); return ground[i] or H end
    local function fire(fromX, fromY, ang, pow, dir)
        local a = math.rad(ang)
        local vx, vy = math.cos(a) * pow * 0.35 * dir, -math.sin(a) * pow * 0.35
        local x, y = fromX, fromY - 20
        trail = {}
        for _ = 1, 3000 do
            vx = vx + wind * 0.01; vy = vy + 0.12
            x, y = x + vx * 0.5, y + vy * 0.5
            trail[#trail + 1] = { x, y }
            if x < 0 or x > W or y > H then return x, y, false end
            if y >= groundAt(x) then
                -- crater
                for i = math.floor((x - 50) / 20), math.floor((x + 50) / 20) do if ground[i] then ground[i] = math.min(H, ground[i] + 25) end end
                return x, y, true
            end
        end
        return x, y, false
    end
    local function hitCheck(x, y, target) return math.abs(x - target.x) < 45 and math.abs(y - target.y) < 60 end
    local function cpuTurn()
        -- CPU searches roughly with noise
        local bestA, bestP, bestD = 45, 60, 1e9
        for a = 25, 70, 5 do for p = 30, 100, 5 do
            local ga = K.copy(ground)
            local x = fire(cpu.x, cpu.y, a, p, -1)
            ground = ga
            local d = math.abs(x - me.x)
            if d < bestD then bestA, bestP, bestD = a, p, d end
        end end
        bestA = bestA + math.random(-4, 4); bestP = bestP + math.random(-5, 5)
        local x, y = fire(cpu.x, cpu.y, bestA, bestP, -1)
        if hitCheck(x, y, me) then score[2] = score[2] + 1; msg = "The computer hit you! Tap New round" ; turn = 0
        else msg = string.format("Computer fired %d° / %d — missed. Your shot", bestA, bestP); turn = 1 end
        me.y, cpu.y = groundAt(me.x), groundAt(cpu.x)
        G.set(string.format("You %d – CPU %d   wind %s%.1f", score[1], score[2], wind >= 0 and "→" or "←", math.abs(wind)))
        G.redraw()
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.sky)
        for i = 0, #ground - 1 do
            local gx = i * 20
            K.fill(bb, x + gx, y + ground[i], 21, h - ground[i], K.C.green)
            K.fill(bb, x + gx, y + ground[i], 21, 8, K.C.lime)
        end
        local function tank(t, col, dir, ang)
            K.rbox(bb, x + t.x - 35, y + t.y - 30, 70, 30, col, K.BLACK, 2, 8)
            local a = math.rad(ang)
            K.line(bb, x + t.x, y + t.y - 30, x + t.x + math.cos(a) * 50 * dir, y + t.y - 30 - math.sin(a) * 50, 8, K.BLACK)
        end
        tank(me, K.C.blue, 1, angle)
        tank(cpu, K.C.red, -1, 45)
        for i = 2, #trail, 2 do K.circle(bb, x + trail[i][1], y + trail[i][2], 3, K.C.orange) end
        if turn == 1 then
            -- aim guide: the first part of the arc, without wind (judging the wind is the game)
            local a = math.rad(angle)
            local vx, vy = math.cos(a) * power * 0.35, -math.sin(a) * power * 0.35
            local px, py = me.x, me.y - 20
            for k = 1, 90 do
                vy = vy + 0.12
                px, py = px + vx * 0.5, py + vy * 0.5
                if px > W or py > H or py >= groundAt(px) then break end
                if k % 9 == 0 then K.circle(bb, x + px, y + py, 5, K.C.navy) end
            end
        end
        K.drawTextL(bb, string.format("Angle %d°   Power %d", angle, power), 30, x + 20, y + 20, K.BLACK, true)
        K.drawTextL(bb, msg or "", 26, x + 20, y + 64, K.C.navy)
        -- wind: an arrow centred right of the label (it points either way, so it can't cover the text)
        local wx = x + w - 270
        K.drawTextL(bb, "Wind", 24, wx, y + 20, K.BLACK)
        local cx, wy = wx + 160, y + 36
        local ex = cx + wind * 30
        K.line(bb, cx, wy, ex, wy, 6, K.C.purple)
        K.circle(bb, cx, wy, 5, K.BLACK)
        if math.abs(wind) >= 0.2 then
            local d = wind > 0 and 1 or -1
            K.poly(bb, { ex + d * 14, wy, ex - d * 4, wy - 12, ex - d * 4, wy + 12 }, K.C.purple)
        end
    end
    local function myShot()
        if turn ~= 1 then return end
        local x, y = fire(me.x, me.y, angle, power, 1)
        me.y, cpu.y = groundAt(me.x), groundAt(cpu.x)
        if hitCheck(x, y, cpu) then score[1] = score[1] + 1; msg = "Direct hit! You win the round. Tap New round"; turn = 0; G.redraw(true); G.set(string.format("You %d – CPU %d", score[1], score[2])) return end
        msg = "Missed — computer's turn"; turn = 2; G.redraw()
        require("ui/uimanager"):scheduleIn(1.2, cpuTurn)
    end
    newRound()
    local function adj(k, d) return function() if k == "a" then angle = K.clamp(angle + d, 5, 85) else power = K.clamp(power + d, 10, 100) end G.redraw() end end
    G = K.game{ title = "Cannon Duel", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Angle −", callback = adj("a", -5) }, { text = "Angle +", callback = adj("a", 5) }, { text = "Power −", callback = adj("p", -5) }, { text = "Power +", callback = adj("p", 5) } },
        { { text = "FIRE!", bg = K.C.lred, callback = myShot }, { text = "Fine −1", callback = adj("p", -1) }, { text = "Fine +1", callback = adj("p", 1) },
          { text = "New round", callback = function() newRound(); G.redraw(true) end } } } }
    G.set(string.format("You %d – CPU %d   wind %s%.1f", score[1], score[2], wind >= 0 and "→" or "←", math.abs(wind))); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_cannon", is_doc_only = false }
