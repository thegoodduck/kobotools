-- Chinese Checkers (Sternhalma): race your ten pegs across the star with steps and chains of jumps
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    -- holes in cube coordinates (x, y, z), x + y + z = 0; the star is two overlapping big triangles
    local HOLES, AT = {}, {}
    for x = -8, 8 do for z = -8, 8 do
        local y = -x - z
        if y >= -8 and y <= 8 and ((x <= 4 and y <= 4 and z <= 4) or (x >= -4 and y >= -4 and z >= -4)) then
            HOLES[#HOLES + 1] = { x, y, z }
            AT[x * 100 + z] = #HOLES
        end
    end end
    local NH = #HOLES
    local DIRS = { { 1, -1, 0 }, { -1, 1, 0 }, { 1, 0, -1 }, { -1, 0, 1 }, { 0, 1, -1 }, { 0, -1, 1 } }
    local ADJ = {}
    for i, h in ipairs(HOLES) do
        ADJ[i] = {}
        for d, v in ipairs(DIRS) do ADJ[i][d] = AT[(h[1] + v[1]) * 100 + (h[3] + v[3])] end
    end
    -- player 1 starts in the bottom point (z >= 5) and goes to the top point (z <= -5); player 2 the other way
    local function home(p, i) local z = HOLES[i][3] if p == 1 then return z >= 5 end return z <= -5 end
    local function target(p, i) return home(3 - p, i) end
    -- progress of a peg towards its goal, 0..16
    local function prog(p, i) local z = HOLES[i][3] return p == 1 and (8 - z) or (z + 8) end

    -- every destination of the peg on i: steps, and any chain of jumps
    local function dests(b, i)
        local out, seen = {}, { [i] = true }
        for d = 1, 6 do local j = ADJ[i][d] if j and b[j] == 0 then out[#out + 1] = { j, false } end end
        local stack = { i }
        while #stack > 0 do
            local f = table.remove(stack)
            for d = 1, 6 do
                local over = ADJ[f][d]
                if over and b[over] ~= 0 and over ~= i then
                    local land = ADJ[over][d]
                    if land and b[land] == 0 and not seen[land] then
                        seen[land] = true
                        out[#out + 1] = { land, true }
                        stack[#stack + 1] = land
                    end
                end
            end
        end
        return out
    end
    local cache = setmetatable({}, { __mode = "k" })
    local function moves(s)
        local ms = cache[s]
        if ms then return ms end
        ms = {}
        local p = s.turn
        for i = 1, NH do
            if s.b[i] == p then
                for _, d in ipairs(dests(s.b, i)) do
                    local gain = prog(p, d[1]) - prog(p, i)
                    -- once in the goal, don't wander out again
                    if not (target(p, i) and not target(p, d[1])) then
                        ms[#ms + 1] = { i, d[1], gain = gain }
                    end
                end
            end
        end
        cache[s] = ms
        return ms
    end
    local function play(s, m)
        local b = {}
        for i = 1, NH do b[i] = s.b[i] end
        b[m[1]] = 0
        b[m[2]] = s.turn
        return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
    end
    -- the goal is full and holds at least one of your pegs (so a peg left at home can't block you forever)
    local function won(s, p)
        local mine = false
        for i = 1, NH do
            if target(p, i) then
                if s.b[i] == 0 then return false end
                if s.b[i] == p then mine = true end
            end
        end
        return mine
    end
    local function score(s, p) local t = 0 for i = 1, NH do if s.b[i] == p then t = t + prog(p, i) end end return t end
    local function inGoal(s, p) local n = 0 for i = 1, NH do if s.b[i] == p and target(p, i) then n = n + 1 end end return n end
    local function over(s)
        if won(s, 1) then return 1 end
        if won(s, 2) then return 2 end
        if #moves(s) == 0 then return 3 - s.turn end
        if s.ply >= 400 then
            local a, c = inGoal(s, 1), inGoal(s, 2)
            if a ~= c then return a > c and 1 or 2 end
            return 0
        end
    end
    -- progress, minus a penalty for the peg furthest behind (stragglers lose races)
    local function side(s, p)
        local t, worst = 0, 99
        for i = 1, NH do
            if s.b[i] == p then
                local g = prog(p, i)
                t = t + g
                if g < worst then worst = g end
                -- stay near the middle line: the centre column is the fastest road
                t = t - math.abs(HOLES[i][1] - HOLES[i][2]) * 0.08
            end
        end
        return t + worst * 0.6
    end
    local function eval(s) return (side(s, 1) - side(s, 2)) * 10 end
    local function newState()
        local b = {}
        for i = 1, NH do b[i] = home(1, i) and 1 or (home(2, i) and 2 or 0) end
        return { b = b, turn = 1, ply = 0 }
    end
    -- ENGINE END

    -- drawing: axial projection, player 1 at the bottom
    local function geom(w, h)
        local sz = math.min(w / (12 * 1.732 + 1.4), h / (24 + 1.4))
        local cx, cy = w / 2, h / 2
        return sz, cx, cy
    end
    local function pos(i, sz, cx, cy)
        local h = HOLES[i]
        local q, r = h[1], h[3]
        return cx + sz * 1.732 * (q + r / 2), cy + sz * 1.5 * r
    end
    local COL = { K.C.blue, K.C.red }
    D.run{
        app = "sternhalma", title = "Chinese Checkers", color = K.rgb(0x6A, 0x2A, 0x5A), on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.4, 1.5, 3.5 }, ai_depth = { 1, 30, 30 }, noise = 40,
        order = function(s, m) return m.gain end,
        rules = "Race your ten pegs from your point of the star (Blue at the bottom) into the opposite point. Blue moves first.\n\nOn your turn move one peg:\n• a step to an empty hole next to it, or\n• a jump over one neighbouring peg (yours or the enemy's) into the empty hole just beyond it, in a straight line. After a jump you may keep jumping, as long as each jump lands in an empty hole: long chains cross the board in one move.\n\nJumped pegs stay where they are; nothing is captured.\n\nYou win when the opposite point is full and holds at least one of your pegs (so a peg left at home can't block you). Pegs that reached the goal don't leave it again.\n\nTap a peg, then one of the marked holes: green for a step, orange for a jump.",
        new = newState,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("in the goal: Blue %d/10 · Red %d/10", inGoal(s, 1), inGoal(s, 2)) end,
        result_text = function(s, r, ctx)
            local who = r == 0 and "Draw" or (ctx.mode() == 3 and (r == 1 and "Blue wins" or "Red wins") or (ctx.human(r) and "You win! ★" or "The computer wins"))
            return string.format("%s · %d moves", who, math.ceil(s.ply / 2))
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local sz, cx, cy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0xF4, 0xEE, 0xE2))
            -- the two goal points tinted
            local dest = {}
            if ui.sel then for _, m in ipairs(moves(s)) do if m[1] == ui.sel then dest[m[2]] = true end end end
            local jump = {}
            if ui.sel then for _, d in ipairs(dests(s.b, ui.sel)) do jump[d[1]] = d[2] end end
            local last = ui.last
            local rad = math.floor(sz * 0.62)
            for i = 1, NH do
                local px, py = pos(i, sz, cx, cy)
                px, py = math.floor(x + px), math.floor(y + py)
                local tint = home(1, i) and K.rgb(0xC8, 0xD8, 0xF4) or (home(2, i) and K.rgb(0xF4, 0xCC, 0xCC) or nil)
                if tint then K.circle(bb, px, py, rad + 6, tint) end
                local v = s.b[i]
                if v == 0 then
                    K.circle(bb, px, py, math.floor(rad * 0.45), K.rgb(0x9A, 0x8A, 0x70))
                else
                    K.circle(bb, px, py, rad + 2, K.BLACK)
                    K.circle(bb, px, py, rad, COL[v])
                    K.circle(bb, px - math.floor(rad * 0.3), py - math.floor(rad * 0.3), math.floor(rad * 0.25), v == 1 and K.C.lblue or K.C.lred)
                end
                if last and not last.pass and (last[2] == i or last[1] == i) then K.circle(bb, px, py, rad + 8, K.C.purple, 3) end
                if ui.sel == i then K.circle(bb, px, py, rad + 9, K.C.yellow, 6) end
                if dest[i] then K.circle(bb, px, py, math.floor(rad * 0.55), jump[i] and K.C.orange or K.C.green) end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local sz, cx, cy = geom(w, h)
            local best, bd = nil, (sz * 0.95) ^ 2
            for i = 1, NH do
                local px, py = pos(i, sz, cx, cy)
                local q = (px - tx) ^ 2 + (py - ty) ^ 2
                if q < bd then best, bd = i, q end
            end
            if not best then return end
            if s.b[best] == s.turn then
                if ui.sel == best then ui.sel = nil else ui.sel = best end
                return true
            end
            if ui.sel then
                for _, m in ipairs(moves(s)) do if m[1] == ui.sel and m[2] == best then ui.sel = nil return m end end
            end
            ui.sel = nil
            return true
        end,
    }
end
