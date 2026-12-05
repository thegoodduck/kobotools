-- Bowling: Ten-pin bowling: pick your line and hook, roll, and score ten frames with strikes and spares
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bowling = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bowling")
    local best = st:readSetting("best", 0)
    local PINS = { { 0, 0 }, { -0.5, 1 }, { 0.5, 1 }, { -1, 2 }, { 0, 2 }, { 1, 2 }, { -1.5, 3 }, { -0.5, 3 }, { 0.5, 3 }, { 1.5, 3 } }
    local standing, rolls, frame, ball, aim, hook, last, G, over
    local function newGame() rolls = {}; frame = 1; ball = 1; aim = 0; hook = 0; over = false; last = nil; standing = {} for i = 1, 10 do standing[i] = true end end
    local function frameScores()
        local out, i = {}, 1
        local total = 0
        for f = 1, 10 do
            local r1 = rolls[i]
            if r1 == nil then break end
            if f < 10 then
                if r1 == 10 then
                    if rolls[i + 1] == nil or rolls[i + 2] == nil then break end
                    total = total + 10 + rolls[i + 1] + rolls[i + 2]; i = i + 1
                else
                    local r2 = rolls[i + 1]
                    if r2 == nil then break end
                    if r1 + r2 == 10 then if rolls[i + 2] == nil then break end total = total + 10 + rolls[i + 2] else total = total + r1 + r2 end
                    i = i + 2
                end
            else
                local r2, r3 = rolls[i + 1], rolls[i + 2]
                if r2 == nil then break end
                if r1 == 10 or r1 + r2 == 10 then if r3 == nil then break end total = total + r1 + r2 + r3 else total = total + r1 + r2 end
            end
            out[f] = total
        end
        return out
    end
    local function marksFor(f)
        -- symbols for frame f
        local i, fr = 1, 1
        while fr < f and rolls[i] do if rolls[i] == 10 then i = i + 1 else i = i + 2 end fr = fr + 1 end
        local s = {}
        local function sym(v, prev) if v == nil then return "" end if v == 10 and (not prev or prev == 10) then return "X" end if prev and prev ~= 10 and prev + v == 10 then return "/" end return v == 0 and "-" or tostring(v) end
        if f < 10 then
            if rolls[i] == 10 then s = { "", "X" } else s = { sym(rolls[i]), sym(rolls[i + 1], rolls[i]) } end
        else
            local a, b, c = rolls[i], rolls[i + 1], rolls[i + 2]
            s = { sym(a), (a == 10) and sym(b) or sym(b, a), (b and ((a == 10 and b ~= 10) or (a ~= 10 and a + b ~= 10 and false))) and sym(c, b) or sym(c) }
        end
        return s
    end
    local function roll()
        if over then return end
        -- ball travels from x = aim at the foul line, drifting by hook; pins at y = 0..3 rows
        local knocked = {}
        local noise = (math.random() - 0.5) * 0.7
        -- where the ball meets the head-pin row decides how well the pins scatter
        local entry = aim + noise + hook * 0.25
        local pocket = math.abs(math.abs(entry) - 0.3) < 0.18 and (entry * hook < 0 or hook == 0 and false) -- angled into the pocket
        local chain = pocket and 0.85 or (math.abs(entry) < 0.12 and 0.45 or 0.55)
        for i, p in ipairs(PINS) do
            if standing[i] then
                local bx = aim + noise + hook * (0.25 + p[2] * 0.2)
                if math.abs(p[1] - bx) < 0.5 then knocked[i] = true end
            end
        end
        -- pins knock their neighbours behind them
        for _ = 1, 2 do
            for i, p in ipairs(PINS) do
                if knocked[i] then
                    for j, q in ipairs(PINS) do
                        if standing[j] and not knocked[j] and q[2] == p[2] + 1 and math.abs(q[1] - p[1]) <= 0.5 and math.random() < chain then knocked[j] = true end
                        if standing[j] and not knocked[j] and q[2] == p[2] and math.abs(q[1] - p[1]) == 1 and math.random() < chain * 0.3 then knocked[j] = true end
                    end
                end
            end
        end
        local n, before = 0, 0
        for i = 1, 10 do if standing[i] then before = before + 1 end end
        for i in pairs(knocked) do standing[i] = false; n = n + 1 end
        rolls[#rolls + 1] = n
        local left = 0
        for i = 1, 10 do if standing[i] then left = left + 1 end end
        last = n == 10 and before == 10 and "STRIKE!" or ((left == 0) and "Spare!" or (n .. " pins"))
        local function reset() for i = 1, 10 do standing[i] = true end end
        if frame < 10 then
            if ball == 1 and left > 0 then ball = 2 else frame = frame + 1; ball = 1; reset() end
        else
            local i = #rolls - ball + 1
            local a, b = rolls[i], rolls[i + 1]
            if ball == 1 then ball = 2; if left == 0 then reset() end
            elseif ball == 2 then
                if a == 10 or a + b == 10 then ball = 3; if left == 0 then reset() end else over = true end
            else over = true end
        end
        if over then
            local fs = frameScores()
            local tot = fs[10] or 0
            last = "Game over: " .. tot .. (tot > best and " — new best!" or "")
            if tot > best then best = tot; st:saveSetting("best", best); st:flush() end
        end
    end
    local function status() G.set(over and last or string.format("Frame %d · ball %d%s · best %d", frame, ball, last and (" · last: " .. last) or "", best)) end
    local function paint(bb, x, y, w, h)
        -- score sheet
        local fs = frameScores()
        local cw = math.floor((w - 20) / 10)
        for f = 1, 10 do
            local fx = x + 10 + (f - 1) * cw
            K.box(bb, fx, y + 6, cw, 96, f == frame and not over and K.C.lyellow or K.WHITE, K.DARK, 2)
            K.drawText(bb, tostring(f), 20, fx, y + 6, cw, 20, K.GRAY)
            local m = marksFor(f)
            for k, sy in ipairs(m) do K.drawText(bb, sy, 22, fx + cw - (#m - k + 1) * (cw / #m), y + 24, cw / #m, 28, (sy == "X" or sy == "/") and K.C.red or K.BLACK, true) end
            if fs[f] then K.drawText(bb, tostring(fs[f]), 26, fx, y + 56, cw, 40, K.C.navy, true) end
        end
        -- lane
        local lx, lw = x + w * 0.2, w * 0.6
        local ly, lh = y + 120, h - 140
        K.fill(bb, lx - 30, ly, 30, lh, K.rgb(0x60, 0x60, 0x68)); K.fill(bb, lx + lw, ly, 30, lh, K.rgb(0x60, 0x60, 0x68))
        K.fill(bb, lx, ly, lw, lh, K.rgb(0xE8, 0xC8, 0x90))
        for k = 1, 6 do K.fill(bb, lx + lw * k / 7, ly, 2, lh, K.rgb(0xD0, 0xB0, 0x78)) end
        for k = -3, 3 do local ax = lx + lw / 2 + k * lw / 9; K.poly(bb, { ax, ly + lh * 0.55, ax - 8, ly + lh * 0.55 + 20, ax + 8, ly + lh * 0.55 + 20 }, K.C.brown) end
        local unit = lw / 5.2
        local px0, py0 = lx + lw / 2, ly + 80
        for i, p in ipairs(PINS) do
            local px, py = px0 + p[1] * unit, py0 + (3 - p[2]) * unit * 0.85
            if standing[i] then K.circle(bb, px, py, unit * 0.28, K.WHITE); K.ring(bb, px, py, unit * 0.28, K.DARK, 2); K.circle(bb, px, py, unit * 0.1, K.C.red)
            else K.circle(bb, px, py, unit * 0.12, K.rgb(0xC0, 0xA0, 0x70)) end
        end
        -- aim line and ball
        local bx = px0 + aim * unit
        local by = ly + lh - 70
        local tx = px0 + (aim + hook * 0.85) * unit
        for k = 0, 20 do local t = k / 20; local qx = bx + (tx - bx) * t * t; local qy = by + (py0 - by) * t; K.circle(bb, qx, qy, 3, K.C.blue) end
        K.circle(bb, bx, by, unit * 0.38, K.C.purple)
        K.circle(bb, bx - 8, by - 8, 5, K.BLACK); K.circle(bb, bx + 8, by - 10, 5, K.BLACK); K.circle(bb, bx, by + 6, 5, K.BLACK)
    end
    newGame()
    G = K.game{ title = "Bowling", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "◀ Aim", callback = function() aim = math.max(-2, aim - 0.25); G.redraw() end }, { text = "Aim ▶", callback = function() aim = math.min(2, aim + 0.25); G.redraw() end },
          { text = "Hook ↰", callback = function() hook = math.max(-1.5, hook - 0.25); G.redraw() end }, { text = "Hook ↱", callback = function() hook = math.min(1.5, hook + 0.25); G.redraw() end } },
        { { text = "Roll!", callback = function() roll(); status(); G.redraw(over) end }, { text = "New game", callback = function() newGame(); status(); G.redraw(true) end },
          { text = "Tips", callback = function() K.viewer("Bowling", "Set where the ball starts with Aim and how much it curves with Hook; the blue dots show its path.\n\nStrikes come from hitting the head pin slightly off-centre (the 'pocket'): try starting a little right with a small left hook.\n\nScoring: a strike (X) scores 10 plus your next two balls; a spare (/) scores 10 plus your next ball. The 10th frame gives bonus balls. A perfect game is 300.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bowling", is_doc_only = false }
