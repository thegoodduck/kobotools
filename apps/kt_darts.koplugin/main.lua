-- Darts 501: Throw at a full-colour dartboard: race the computer from 501 down to a double. Three skill levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.darts = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("darts")
    local skill = st:readSetting("skill", 2)
    local ORDER = { 20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5 }
    local score, turn, darts, marks, msg, wins, G, over, turnStart
    local function gauss() return math.sqrt(-2 * math.log(math.max(1e-9, math.random()))) * math.cos(2 * math.pi * math.random()) end
    -- r in board units (170 = outer double), angle in radians (0 = right, counter-clockwise = up)
    local function scoreAt(px, py)
        local r = math.sqrt(px * px + py * py)
        if r <= 6.35 then return 50, true, "Bull" end
        if r <= 15.9 then return 25, false, "25" end
        if r > 170 then return 0, false, "Miss" end
        local a = math.deg(math.atan2(-py, px))
        local idx = math.floor(((90 - a + 9) % 360) / 18) + 1
        local n = ORDER[idx]
        if r >= 99 and r <= 107 then return 3 * n, false, "T" .. n end
        if r >= 162 then return 2 * n, true, "D" .. n end
        return n, false, tostring(n)
    end
    local function aimPoint(label)
        -- board coordinates of the centre of a target like "T20", "D16", "Bull", "19"
        if label == "Bull" then return 0, 0 end
        local kind, n = label:match("^([TD]?)(%d+)$")
        n = tonumber(n)
        local idx
        for i, v in ipairs(ORDER) do if v == n then idx = i end end
        local a = math.rad(90 - (idx - 1) * 18)
        local r = kind == "T" and 103 or (kind == "D" and 166 or 135)
        return r * math.cos(a), -r * math.sin(a)
    end
    local SD = { 34, 22, 13 }
    local function newGame() score = { 501, 501 }; turn = 1; darts = 0; marks = {}; msg = "Your throw — tap where to aim"; over = false; turnStart = 501 end
    wins = st:readSetting("wins", 0)
    local function throw(ax, ay, who)
        local sd = who == 1 and 16 or SD[skill]
        local hx, hy = ax + gauss() * sd, ay + gauss() * sd
        local pts, dbl, name = scoreAt(hx, hy)
        marks[#marks + 1] = { hx, hy, who }
        darts = darts + 1
        local left = score[who] - pts
        if left < 0 or left == 1 or (left == 0 and not dbl) then
            score[who] = turnStart
            msg = (who == 1 and "You" or "Computer") .. " hit " .. name .. " — bust!"
            darts = 3
        elseif left == 0 then
            score[who] = 0
            over = true
            msg = (who == 1 and "You win" or "Computer wins") .. " with " .. name .. "!"
            if who == 1 then wins = wins + 1; st:saveSetting("wins", wins); st:flush() end
        else
            score[who] = left
            msg = (who == 1 and "You" or "Computer") .. ": " .. name .. " (" .. pts .. ")"
        end
    end
    local function cpuTarget()
        local s = score[2]
        if s == 50 then return "Bull" end
        if s <= 40 and s % 2 == 0 then return "D" .. (s / 2) end
        if s <= 40 then return "1" end
        if s <= 60 then return tostring(s - 40 > 20 and 20 or s - 40) end
        if s < 100 then return "T" .. math.min(20, math.floor((s - 40) / 3)) end
        return "T20"
    end
    local cpuStep
    local function endTurn()
        darts = 0
        turn = 3 - turn
        turnStart = score[turn]
        marks = {}
        if turn == 2 and not over then UIManager:scheduleIn(1, cpuStep) end
    end
    cpuStep = function()
        if over or turn ~= 2 then return end
        local ax, ay = aimPoint(cpuTarget())
        throw(ax, ay, 2)
        G.set(msg); G.redraw()
        if over then G.redraw(true) return end
        if darts >= 3 then UIManager:scheduleIn(1.5, function() endTurn(); msg = "Your throw — tap where to aim"; G.set(msg); G.redraw() end)
        else UIManager:scheduleIn(1, cpuStep) end
    end
    local function geom(w, h) local R = math.floor(math.min(w, h * 0.78) / 2) - 20; return w / 2, R + 20, R end
    local function paint(bb, x, y, w, h)
        local cx, cy, R = geom(w, h)
        cx, cy = x + cx, y + cy
        local s = R / 190
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x2A, 0x30))
        K.circle(bb, cx, cy, R, K.BLACK)
        local red, green, cream, black = K.rgb(0xD0, 0x20, 0x20), K.rgb(0x10, 0x90, 0x40), K.rgb(0xF4, 0xE6, 0xC0), K.rgb(0x18, 0x18, 0x18)
        local function ring(r1, r2, odd, even)
            for i = 1, 20 do
                local a0, a1 = math.rad(90 - (i - 1) * 18 + 9), math.rad(90 - (i - 1) * 18 - 9)
                local pts = {}
                for k = 0, 6 do local a = a0 + (a1 - a0) * k / 6; pts[#pts + 1] = cx + r2 * s * math.cos(a); pts[#pts + 1] = cy - r2 * s * math.sin(a) end
                for k = 6, 0, -1 do local a = a0 + (a1 - a0) * k / 6; pts[#pts + 1] = cx + r1 * s * math.cos(a); pts[#pts + 1] = cy - r1 * s * math.sin(a) end
                K.poly(bb, pts, i % 2 == 1 and odd or even)
            end
        end
        ring(162, 170, red, green); ring(107, 162, black, cream); ring(99, 107, red, green); ring(15.9, 99, black, cream)
        K.circle(bb, cx, cy, 15.9 * s, green); K.circle(bb, cx, cy, 6.35 * s, red)
        for i, n in ipairs(ORDER) do
            local a = math.rad(90 - (i - 1) * 18)
            K.drawText(bb, tostring(n), math.floor(22 * s * 1.6), cx + 181 * s * math.cos(a) - 30, cy - 181 * s * math.sin(a) - 16, 60, 32, K.WHITE, true)
        end
        for _, m in ipairs(marks) do
            local mx, my = cx + m[1] * s, cy + m[2] * s
            K.circle(bb, mx, my, 9, m[3] == 1 and K.C.cyan or K.C.yellow); K.ring(bb, mx, my, 9, K.BLACK, 2)
        end
        local ty = y + 2 * R + 50
        local bw = math.floor((w - 60) / 2)
        for p = 1, 2 do
            local bx = x + 20 + (p - 1) * (bw + 20)
            K.rrect(bb, bx, ty, bw, 110, turn == p and (p == 1 and K.C.blue or K.C.orange) or K.rgb(0x50, 0x50, 0x58), 16)
            K.drawText(bb, p == 1 and "You" or ("Computer (" .. ({ "easy", "medium", "pro" })[skill] .. ")"), 24, bx, ty + 4, bw, 34, K.WHITE, true)
            K.drawText(bb, tostring(score[p]), 56, bx, ty + 36, bw, 70, K.WHITE, true)
        end
        if turn == 1 and not over then K.drawText(bb, "Darts left: " .. (3 - darts), 24, x, ty + 120, w, 32, K.WHITE) end
    end
    local function tap(tx, ty)
        if over or turn ~= 1 or darts >= 3 then return end
        local cx, cy, R = geom(G.bw, G.bh)
        local s = R / 190
        throw((tx - cx) / s, (ty - cy) / s, 1)
        G.set(msg); G.redraw(over)
        if not over and darts >= 3 then UIManager:scheduleIn(1.5, function() endTurn(); msg = "Computer's turn…"; G.set(msg); G.redraw() end) end
    end
    newGame()
    G = K.game{ title = "Darts 501", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New game", callback = function() newGame(); G.set(msg); G.redraw(true) end },
          { text = "Opponent…", callback = function() K.choose("Computer skill", { "Easy", "Medium", "Pro" }, function(i) skill = i; st:saveSetting("skill", i); st:flush(); G.redraw() end) end },
          { text = "Rules", callback = function() K.viewer("Darts 501", "Both players start on 501. Each turn you throw three darts; tap the board where you aim — your hand wobbles a little, so darts land near where you tapped.\n\nThe outer thin ring doubles a number, the inner thin ring triples it. The green ring is 25, the red bull 50.\n\nYou must finish exactly on 0 with a double (or the bull). Going below 0, landing on 1, or reaching 0 without a double is a bust: your score goes back to what it was before the turn.\n\nYou've won " .. wins .. " games.") end } } } }
    G.set(msg); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_darts", is_doc_only = false }
