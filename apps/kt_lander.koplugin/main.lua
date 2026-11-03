-- Lunar Lander: Turn-based moon landing: choose thrust each second, land softly on the pad. Levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lander = function(on_close)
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
        for i = 1, 40 do K.circle(bb, x + (i * 97) % w, y + (i * 53) % math.floor(h * 0.6), 2, K.WHITE) end
        local gy = y + h - 120
        K.fill(bb, x, gy, w, 120, K.GRAY)
        local padx = x + w / 2
        K.fill(bb, padx - 70, gy - 10, 140, 12, K.C.yellow)
        local maxAlt = 1000 + level * 150
        local ly = gy - 40 - math.floor((h - 260) * math.max(0, s.alt) / maxAlt)
        local lx = padx + s.x * 2
        K.poly(bb, { lx - 30, ly + 30, lx + 30, ly + 30, lx + 20, ly - 10, lx - 20, ly - 10 }, K.LIGHT)
        K.circle(bb, lx, ly - 22, 18, K.C.lblue)
        K.line(bb, lx - 30, ly + 30, lx - 42, ly + 48, 4, K.WHITE); K.line(bb, lx + 30, ly + 30, lx + 42, ly + 48, 4, K.WHITE)
        -- gauges
        K.drawTextL(bb, string.format("Fuel %d", s.fuel), 26, x + 16, y + 16, K.C.yellow, true)
        K.fill(bb, x + 16, y + 52, math.floor(260 * s.fuel / 300), 16, K.C.orange)
        K.drawTextL(bb, string.format("Speed %.1f", s.vel), 26, x + w - 260, y + 16, s.vel < -8 and K.C.red or K.C.lime, true)
        for i = 1, math.min(5, #s.log) do K.drawTextL(bb, s.log[i], 20, x + 16, y + 90 + (i - 1) * 30, K.LIGHT) end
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
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lander", is_doc_only = false }
