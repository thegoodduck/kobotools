-- Paper Soccer: the school-desk classic. Draw the ball's path line by line, bounce off old lines for extra moves, score in the goal.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.papersoccer = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local W, H = 9, 11 -- points per row / field rows (1..11); goals at rows 0 and 12, columns 4..6
    local DIRS = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local function idx(r, c) return r * 10 + c end
    local function ekey(a, b) if a > b then a, b = b, a end return a * 200 + b end
    local function valid(r, c)
        if c < 1 or c > W then return false end
        if r >= 1 and r <= H then return true end
        return (r == 0 or r == H + 1) and c >= 4 and c <= 6
    end
    local function isGoal(r) return r == 0 or r == H + 1 end
    local function moves(s)
        local out = {}
        local r, c = s.r, s.c
        for _, d in ipairs(DIRS) do
            local tr, tc = r + d[1], c + d[2]
            if valid(tr, tc) and not s.used[ekey(idx(r, c), idx(tr, tc))] then
                if not isGoal(tr) or (c >= 4 and c <= 6) then out[#out + 1] = { tr, tc } end
            end
        end
        return out
    end
    local function play(s, m)
        local used, vis = D.copy1(s.used), D.copy1(s.vis)
        used[ekey(idx(s.r, s.c), idx(m[1], m[2]))] = s.turn
        local bounce = vis[idx(m[1], m[2])] and not isGoal(m[1])
        vis[idx(m[1], m[2])] = true
        return { r = m[1], c = m[2], used = used, vis = vis, turn = bounce and s.turn or 3 - s.turn, ply = s.ply + 1 }
    end
    local function over(s)
        if s.r == 0 then return 1 end
        if s.r == H + 1 then return 2 end
        if s.ply > 400 then return 0 end
    end
    local function eval(s)
        local e = (6 - s.r) * 10 - math.abs(s.c - 5) * (s.r <= 3 and 2 or 0) + math.abs(s.c - 5) * (s.r >= 9 and 2 or 0)
        return e
    end
    local COL = { K.C.blue, K.C.red }
    local function geom(w, h)
        local cs = math.floor(math.min(w / (W + 0.6), h / (H + 2.6)))
        return cs, math.floor((w - cs * (W - 1)) / 2), math.floor((h - cs * (H + 1)) / 2)
    end
    D.run{
        app = "papersoccer", title = "Paper Soccer", color = K.C.green, on_close = on_close, square = false,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 30, 30 }, noise = 15,
        order = function(s, m) return s.turn == 1 and -m[1] or m[1] end,
        rules = "Get the ball into the other goal. Blue attacks the TOP goal, Red the bottom one.\n\nOn your turn the ball moves one step to any of the 8 neighbouring points, drawing a line. A line can never be drawn twice, and the ball can't run along the edge of the pitch.\n\nBounce: if the ball lands on a point that already has a line touching it (or on the edge of the pitch), you move again — chains of bounces are where the fun is.\n\nIf the ball gets stuck with no free line, the player who has to move loses.\n\nTap a green dot next to the ball to kick it there.",
        new = function()
            local vis = {}
            for r = 1, H do vis[idx(r, 1)] = true; vis[idx(r, W)] = true end
            for c = 1, W do vis[idx(1, c)] = true; vis[idx(H, c)] = true end
            vis[idx(6, 5)] = true
            local used = {}
            for r = 1, H - 1 do used[ekey(idx(r, 1), idx(r + 1, 1))] = 3; used[ekey(idx(r, W), idx(r + 1, W))] = 3 end
            for c = 1, W - 1 do
                if not (c == 4 or c == 5) then
                    used[ekey(idx(1, c), idx(1, c + 1))] = 3; used[ekey(idx(H, c), idx(H, c + 1))] = 3
                end
            end
            return { r = 6, c = 5, used = used, vis = vis, turn = 1, ply = 0 }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return s.turn == 1 and "attack ↑" or "attack ↓" end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cs, ox, oy = geom(w, h)
            local function P(r, c) return x + ox + (c - 1) * cs, y + oy + r * cs end
            K.fill(bb, x, y, w, h, K.WHITE)
            local fx, fy = P(1, 1)
            K.fill(bb, fx, fy, cs * (W - 1), cs * (H - 1), K.C.lgreen)
            for r = 1, H do local a, b = P(r, 1) local c2 = P(r, W) K.line(bb, a, b, c2, b, 1, K.GRAY) end
            for c = 1, W do local a, b = P(1, c) local _, d2 = P(H, c) K.line(bb, a, b, a, d2, 1, K.GRAY) end
            -- goals
            local g1x, g1y = P(0, 4)
            K.fill(bb, g1x, g1y, cs * 2, cs, K.C.lblue)
            local g2x, g2y = P(H, 4)
            K.fill(bb, g2x, g2y, cs * 2, cs, K.C.lred)
            K.border(bb, g1x, g1y, cs * 2, cs + 2, 4, K.C.blue)
            K.border(bb, g2x, g2y, cs * 2, cs, 4, K.C.red)
            K.drawText(bb, "Blue scores here", math.floor(cs * 0.3), g1x - cs * 3, g1y, cs * 3, cs, K.C.blue, true)
            K.drawText(bb, "Red scores here", math.floor(cs * 0.3), g2x - cs * 3, g2y, cs * 3, cs, K.C.red, true)
            K.border(bb, fx, fy, cs * (W - 1), cs * (H - 1), 5, K.BLACK)
            K.fill(bb, g1x, fy - 2, cs * 2, 5, K.C.lgreen)
            K.fill(bb, g2x, fy + cs * (H - 1) - 2, cs * 2, 5, K.C.lgreen)
            -- drawn lines
            for k, o in pairs(s.used) do
                if o ~= 3 then
                    local a, b = math.floor(k / 200), k % 200
                    local x0, y0 = P(math.floor(a / 10), a % 10)
                    local x1, y1 = P(math.floor(b / 10), b % 10)
                    K.line(bb, x0, y0, x1, y1, 5, COL[o])
                end
            end
            local bx, by = P(s.r, s.c)
            if ctx.human(s.turn) and not ctx.thinking() then
                for _, m in ipairs(moves(s)) do
                    local mx, my = P(m[1], m[2])
                    D.stone(K, bb, mx, my, cs * 0.2, s.vis[idx(m[1], m[2])] and K.C.yellow or K.C.green)
                end
            end
            K.circle(bb, bx, by, cs * 0.3, K.BLACK)
            K.circle(bb, bx, by, cs * 0.22, K.WHITE)
            K.circle(bb, bx, by, cs * 0.1, K.BLACK)
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h)
            local best, bd = nil, (cs * 0.75) ^ 2
            for _, m in ipairs(moves(s)) do
                local d = (ox + (m[2] - 1) * cs - tx) ^ 2 + (oy + m[1] * cs - ty) ^ 2
                if d < bd then bd, best = d, m end
            end
            return best
        end,
        result_text = function(s, r, ctx)
            if r == 0 then return "Draw" end
            local scored = s.r == 0 or s.r == H + 1
            local who = ctx.mode() == 3 and ({ "Blue", "Red" })[r] or (ctx.human(r) and "You" or "The computer")
            return scored and (who .. (who == "You" and " score! ⚽ Win ★" or " scores — wins")) or (who .. " win" .. (who == "You" and "" or "s") .. ": the ball is stuck")
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_papersoccer", is_doc_only = false }
