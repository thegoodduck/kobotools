-- Lunar Lander: Turn-based moon landing: choose thrust each second, land softly on the pad. Levels
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("lander")
    local level = st:readSetting("level", 1)
    local s, G
    local function setup()
        s = { alt = 1000 + level * 150, vel = -20 - level * 2, fuel = math.max(120, 300 - level * 15), t = 0, x = 0, vx = (level > 3) and (math.random(-8, 8)) or 0, pad = 0, over = false, log = {} }
        s.gravity = 1.62 + (level > 6 and 0.6 or 0)
    end
    local function status()
        if s.over then return end
        G.set(string.format("Level %d   altitude %d m   speed %.1f m/s   fuel %d", level, s.alt, s.vel, s.fuel))
    end
    local function step(thrust, side)
        if s.over then return end
        thrust = math.min(thrust, s.fuel)
        s.fuel = s.fuel - thrust - math.abs(side or 0)
        s.last, s.lastSide = thrust, side or 0
        s.vel = s.vel - s.gravity + thrust * 0.5
        s.vx = s.vx + (side or 0) * 1.5
        s.alt = s.alt + s.vel
        s.x = s.x + s.vx
        s.t = s.t + 1
        table.insert(s.log, 1, string.format("t=%ds thrust %d → alt %d, v %.1f", s.t, thrust, math.max(0, s.alt), s.vel))
        if s.alt <= 0 then
            s.over = true
            s.alt = 0
            local onPad = math.abs(s.x) < 60
            if s.vel > -4 and math.abs(s.vx) < 4 and onPad then
                level = level + 1; st:saveSetting("level", level); st:flush()
                G.set(string.format("Perfect landing! %.1f m/s with %d fuel left → level %d", s.vel, s.fuel, level))
            elseif s.vel > -8 and onPad then G.set(string.format("Hard landing (%.1f m/s) — dented but alive. Try again", s.vel))
            else G.set(onPad and string.format("CRASH at %.1f m/s!", s.vel) or "Missed the landing pad!") end
            G.redraw(true); return
        end
        status(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.navy)
        -- stars: a fixed pseudo-random scatter (same every redraw, no lattice)
        -- exact LCG (the multiplier is split in 16-bit halves so no product passes 2^53); positions
        -- come from the high bits, since the low bits of this generator repeat quickly
        local r = 12345
        local function nxt(n) r = ((r * 16838 % 32768) * 65536 + r * 20077 + 12345) % 2147483648; return math.floor(r / 2147483648 * n) end
        for _ = 1, 45 do
            local sx, sy = nxt(w), nxt(math.floor(h * 0.7))
            K.circle(bb, x + sx, y + sy, nxt(3) == 0 and 3 or 2, K.WHITE)
        end
        local gy = y + h - 120
        K.fill(bb, x, gy, w, 120, K.GRAY)
        for i, c in ipairs({ { 0.12, 50, 14 }, { 0.3, 90, 30 }, { 0.72, 60, 18 }, { 0.9, 34, 62 }, { 0.55, 26, 70 } }) do
            K.circle(bb, x + math.floor(w * c[1]), gy + c[3] + 20, math.floor(c[2] / 2), i % 2 == 0 and K.DARK or K.LIGHT)
        end
        local padx = x + w / 2
        K.fill(bb, padx - 70, gy - 10, 140, 12, K.C.yellow)
        local maxAlt = 1000 + level * 150
        local ly = gy - 60 - math.floor((h - 300) * math.max(0, s.alt) / maxAlt)
        local lx = math.max(x + 60, math.min(x + w - 60, padx + s.x * 2))
        if not s.over and (s.last or 0) > 0 then
            -- exhaust flame, longer for harder thrust
            local fl = 14 + s.last * 6
            K.poly(bb, { lx - 16, ly + 45, lx + 16, ly + 45, lx, ly + 45 + fl }, K.C.orange)
            K.poly(bb, { lx - 8, ly + 45, lx + 8, ly + 45, lx, ly + 45 + fl * 0.6 }, K.C.yellow)
        end
        if not s.over and (s.lastSide or 0) ~= 0 then
            local sx = lx - s.lastSide * 52
            K.poly(bb, { sx, ly + 6, sx, ly + 22, sx - s.lastSide * 26, ly + 14 }, K.C.orange)
        end
        K.poly(bb, { lx - 45, ly + 45, lx + 45, ly + 45, lx + 30, ly - 15, lx - 30, ly - 15 }, K.LIGHT)
        K.circle(bb, lx, ly - 33, 27, K.C.lblue)
        K.line(bb, lx - 45, ly + 45, lx - 63, ly + 72, 5, K.WHITE); K.line(bb, lx + 45, ly + 45, lx + 63, ly + 72, 5, K.WHITE)
        if s.over and s.alt <= 0 and s.vel <= -8 then
            for i = 0, 7 do local a = i * math.pi / 4
                K.line(bb, lx, ly + 20, lx + math.floor(math.cos(a) * 90), ly + 20 + math.floor(math.sin(a) * 70), 6, K.C.orange) end
        end
        -- gauges
        K.drawTextL(bb, string.format("Fuel %d", s.fuel), 26, x + 16, y + 16, K.C.yellow, true)
        K.fill(bb, x + 16, y + 52, math.floor(260 * s.fuel / 300), 16, K.C.orange)
        K.drawTextL(bb, string.format("Speed %.1f", s.vel), 26, x + w - 260, y + 16, s.vel < -8 and K.C.red or K.C.lime, true)
        for i = 1, math.min(5, #s.log) do K.drawTextL(bb, s.log[i], 24, x + 16, y + 90 + (i - 1) * 34, K.LIGHT) end
    end
    setup()
    G = K.game{ title = "Lunar Lander", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Coast (0)", callback = function() step(0) end }, { text = "Thrust 3", callback = function() step(3) end }, { text = "Thrust 5", bg = K.C.lorange, callback = function() step(5) end },
          { text = "Thrust 8", callback = function() step(8) end } },
        { { text = "◀ Side", callback = function() step(0, -1) end }, { text = "Side ▶", callback = function() step(0, 1) end },
          { text = "Restart", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Help", callback = function() K.viewer("Lunar Lander", "Each button press is one second of flight. Gravity pulls you down 1.6 m/s every second; thrust 5 roughly cancels it and uses 5 fuel. Touch down on the yellow pad slower than 4 m/s to pass the level. From level 4 you drift sideways — use the side thrusters (1 fuel each).") end } } } }
    status(); G.show()
end
