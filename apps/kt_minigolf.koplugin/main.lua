-- Mini Golf: Turn-based mini golf: tap to aim and set power, ball path is traced. Endless holes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.minigolf = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("minigolf")
    local hole = st:readSetting("hole", 1)
    local best = st:readSetting("best") or {}
    local L = K.layout(1)
    local W, H = L.bw, L.avail
    local ball, cup, walls, water, strokes, trail, sunk, G
    local function rect(x, y, w, h) return { x = x, y = y, w = w, h = h } end
    local function setup()
        math.randomseed(hole * 7919)
        walls, water = {}, {}
        local m = 40
        ball = { x = W / 2 + math.random(-200, 200), y = H - 120 }
        cup = { x = W / 2 + math.random(-300, 300), y = 140, r = 26 }
        local nw = math.min(6, 1 + math.floor(hole / 2))
        for _ = 1, nw do
            local horiz = math.random(2) == 1
            local wx, wy = math.random(m, W - 300), math.random(260, H - 300)
            walls[#walls + 1] = horiz and rect(wx, wy, math.random(180, 380), 24) or rect(wx, wy, 24, math.random(160, 320))
        end
        if hole >= 3 then for _ = 1, math.min(3, math.floor(hole / 3)) do water[#water + 1] = rect(math.random(m, W - 260), math.random(300, H - 320), math.random(120, 220), math.random(80, 140)) end end
        strokes, trail, sunk = 0, {}, false
        K.seed()
    end
    local function inRect(r, x, y, pad) pad = pad or 0; return x >= r.x - pad and x <= r.x + r.w + pad and y >= r.y - pad and y <= r.y + r.h + pad end
    local function shoot(tx, ty)
        local dx, dy = tx - ball.x, ty - ball.y
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist < 10 then return end
        local power = math.min(dist, 600) / 600 * 34
        local vx, vy = dx / dist * power, dy / dist * power
        local x, y = ball.x, ball.y
        local sx, sy = x, y
        trail = { { x, y } }
        strokes = strokes + 1
        local R = 14
        for step = 1, 2000 do
            local nx, ny = x + vx, y + vy
            if nx < R or nx > W - R then vx = -vx; nx = x end
            if ny < R or ny > H - R then vy = -vy; ny = y end
            for _, wl in ipairs(walls) do
                if inRect(wl, nx, ny, R) then
                    if not inRect(wl, x, ny, R) then vx = -vx elseif not inRect(wl, nx, y, R) then vy = -vy else vx, vy = -vx, -vy end
                    nx, ny = x, y
                end
            end
            x, y = nx, ny
            vx, vy = vx * 0.985, vy * 0.985
            if step % 3 == 0 then trail[#trail + 1] = { x, y } end
            local cd = math.sqrt((x - cup.x) ^ 2 + (y - cup.y) ^ 2)
            local sp = math.sqrt(vx * vx + vy * vy)
            if cd < cup.r and sp < 22 then sunk = true; x, y = cup.x, cup.y; break end
            for _, wt in ipairs(water) do
                if inRect(wt, x, y) then strokes = strokes + 1; x, y = sx, sy; G.set("Splash! +1 penalty, back to where you were"); vx, vy = 0, 0 end
            end
            if sp < 0.3 then break end
        end
        ball.x, ball.y = x, y
        trail[#trail + 1] = { x, y }
        if sunk then
            if not best[hole] or strokes < best[hole] then best[hole] = strokes end
            hole = hole + 1
            st:saveSetting("hole", hole); st:saveSetting("best", best); st:flush()
            G.set(string.format("In the hole in %d! %s  → Next hole", strokes, strokes == 1 and "HOLE IN ONE!" or ""))
        else G.set(string.format("Hole %d   strokes %d", hole, strokes)) end
        G.redraw(sunk)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.green)
        K.border(bb, x, y, w, h, 12, K.C.brown)
        for _, wt in ipairs(water) do K.rbox(bb, x + wt.x, y + wt.y, wt.w, wt.h, K.C.cyan, false, 0, 30) end
        for _, wl in ipairs(walls) do K.fill(bb, x + wl.x, y + wl.y, wl.w, wl.h, K.C.brown) end
        K.circle(bb, x + cup.x, y + cup.y, cup.r, K.BLACK)
        K.fill(bb, x + cup.x - 2, y + cup.y - 90, 4, 90, K.WHITE)
        K.poly(bb, { x + cup.x + 2, y + cup.y - 90, x + cup.x + 50, y + cup.y - 75, x + cup.x + 2, y + cup.y - 60 }, K.C.red)
        for i = 2, #trail do K.line(bb, x + trail[i - 1][1], y + trail[i - 1][2], x + trail[i][1], y + trail[i][2], 3, K.C.lyellow) end
        if not sunk then K.disc(bb, x + ball.x, y + ball.y, 14, K.WHITE, K.BLACK, 3) end
    end
    setup()
    G = K.game{ title = "Mini Golf", color = K.C.green, paint = paint, on_close = on_close,
        tap = function(tx, ty) if not sunk then G.set(string.format("Hole %d   strokes %d", hole, strokes + 1)); shoot(tx, ty) end end,
        rows = { { { text = "Next hole", callback = function() if not sunk then hole = hole + 1; st:saveSetting("hole", hole); st:flush() end setup(); G.set("Hole " .. hole .. (best[hole] and ("   best " .. best[hole]) or "")); G.redraw(true) end },
            { text = "Restart hole", callback = function() setup(); G.set("Hole " .. hole); G.redraw(true) end },
            { text = "Hole 1", callback = function() hole = 1; st:saveSetting("hole", 1); st:flush(); setup(); G.set("Hole 1"); G.redraw(true) end },
            { text = "Help", callback = function() K.viewer("Mini Golf", "Tap where you want to hit the ball: the direction is towards your tap, and the further away you tap, the harder the shot. The path is traced in yellow. Walls bounce, water costs a stroke. Sink it in the cup with the red flag.") end } } } }
    G.set("Hole " .. hole .. " — tap to aim; farther = harder"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_minigolf", is_doc_only = false }
