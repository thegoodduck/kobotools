-- Royal Game of Ur: the 4,500-year-old race game from Mesopotamia. Four coin-dice, rosettes, and ruthless knock-backs.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ur = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local NP = 7
    local ROSETTE = { [4] = true, [8] = true, [14] = true }
    -- path position (1..14) -> grid cell (row, col) on the 3x8 board; player 1 uses the bottom row
    local function cell(p, pos)
        local own = p == 1 and 3 or 1
        if pos <= 4 then return own, 5 - pos end
        if pos <= 12 then return 2, pos - 4 end
        return own, 21 - pos
    end
    local function roll() local n = 0 for _ = 1, 4 do if math.random() < 0.5 then n = n + 1 end end return n end
    local function at(s, p, pos) for i = 1, NP do if s.pos[p][i] == pos then return i end end end
    local function moves(s)
        local out, seen = {}, {}
        local p, o, d = s.turn, 3 - s.turn, s.roll
        if d == 0 then return out end
        for i = 1, NP do
            local f = s.pos[p][i]
            if f < 15 and not seen[f] then
                seen[f] = true
                local t = f + d
                if t <= 15 and (t == 15 or not at(s, p, t)) and not (t == 8 and at(s, o, 8)) then
                    out[#out + 1] = { i, f, t, cap = (t >= 5 and t <= 12 and at(s, o, t)) and true or nil }
                end
            end
        end
        return out
    end
    local function clone(s) return { pos = { D.copy1(s.pos[1]), D.copy1(s.pos[2]) }, turn = s.turn, roll = s.roll, dice = s.dice } end
    local function dice() local t = {} local n = 0 for i = 1, 4 do t[i] = math.random() < 0.5 and 1 or 0; n = n + t[i] end return t, n end
    local function newRoll(n) n.dice, n.roll = dice() return n end
    local function play(s, m)
        local n = clone(s)
        local p, o = s.turn, 3 - s.turn
        n.pos[p][m[1]] = m[3]
        if m.cap then n.pos[o][at(s, o, m[3])] = 0 end
        if not ROSETTE[m[3]] then n.turn = o end
        return newRoll(n)
    end
    local function pass(s)
        local n = clone(s)
        n.turn = 3 - s.turn
        return newRoll(n)
    end
    local function over(s)
        for p = 1, 2 do
            local done = true
            for i = 1, NP do if s.pos[p][i] < 15 then done = false end end
            if done then return p end
        end
    end
    local P_ROLL = { [0] = 1 / 16, 4 / 16, 6 / 16, 4 / 16, 1 / 16 }
    -- danger: chance an enemy behind us on the shared lane can hit square t next turn
    local function danger(s, o, t)
        if t < 5 or t > 12 or t == 8 then return 0 end
        local pr = 0
        for d = 1, 4 do
            local from = t - d
            if (from >= 5 or (from >= 1 and from <= 4)) and at(s, o, from) then pr = pr + P_ROLL[d] end
            if from == 0 and at(s, o, 0) then pr = pr + P_ROLL[d] end
        end
        return math.min(pr, 1)
    end
    local function ai(s, level)
        local ms = moves(s)
        local p, o = s.turn, 3 - s.turn
        local best, bv = nil, -math.huge
        for _, m in ipairs(ms) do
            local f, t = m[2], m[3]
            local v = (t - f) * 1
            if m.cap then v = v + 6 + t * 0.4 end
            if ROSETTE[t] then v = v + (t == 8 and 7 or 4) end
            if t == 15 then v = v + 3 end
            if f == 8 then v = v - 3 end -- leaving the safe middle rosette
            if level >= 2 then
                v = v - danger(s, o, t) * (6 + t * 0.6)
                v = v + danger(s, o, f) * (6 + f * 0.6)
            end
            if level == 1 then v = v + math.random() * 8 else v = v + math.random() * 0.2 end
            if v > bv then bv, best = v, m end
        end
        return best
    end
    local COL = { K.C.blue, K.C.red }
    local geo -- board geometry, shared by paint and tap
    local function layout(w, h)
        local cs = math.floor(math.min(w / 8.4, h / 6.2))
        local ox = math.floor((w - cs * 8) / 2)
        local oy = math.floor(cs * 1.4)
        return { cs = cs, ox = ox, oy = oy, pool = { [2] = oy - cs * 1.25, [1] = oy + cs * 3 + cs * 0.25 } }
    end
    D.run{
        app = "ur", title = "Royal Game of Ur", color = K.C.orange, on_close = on_close, square = false,
        names = { "Blue", "Red" }, ai = ai, pass = pass, version = 1,
        rules = "Race all 7 of your pieces along your path and off the board before your opponent.\n\nThe dice are four coins: the number of marked faces (0–4) is how far you move — 2 is the most common roll. Rolling 0 means you miss your turn.\n\nYour path: in along your own row (from the right-hand side of the near block), up the shared middle lane, then back along your own row to the small block and off with an exact roll.\n\n✿ Rosettes: landing on one gives you another roll. The middle rosette is a safe haven: nobody can be knocked off it.\n\nLanding on an enemy piece in the shared lane knocks it back to the start. You can't land on your own pieces.\n\nTap the piece you want to move (or your waiting pile to bring a new piece in).",
        new = function()
            local s = { pos = { {}, {} }, turn = 1 }
            for p = 1, 2 do for i = 1, NP do s.pos[p][i] = 0 end end
            return newRoll(s)
        end,
        moves = moves, play = play, over = over,
        status = function(s) return "rolled " .. s.roll .. (s.roll == 0 and " — no move" or "") end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local L = layout(w, h)
            geo = L
            local cs = L.cs
            local legal = {}
            if ctx.human(s.turn) and not ctx.thinking() then for _, m in ipairs(moves(s)) do legal[m[2]] = m end end
            for r = 1, 3 do for c = 1, 8 do
                if r == 2 or c <= 4 or c >= 7 then
                    local ax, ay = x + L.ox + (c - 1) * cs, y + L.oy + (r - 1) * cs
                    K.fill(bb, ax, ay, cs, cs, K.C.lbrown)
                    K.border(bb, ax, ay, cs, cs, 3, K.C.brown)
                    local ros = (c == 1 and r ~= 2) or (c == 7 and r ~= 2) or (r == 2 and c == 4)
                    if ros then
                        K.circle(bb, ax + cs / 2, ay + cs / 2, cs * 0.38, K.C.pink)
                        K.drawText(bb, "✿", math.floor(cs * 0.55), ax, ay, cs, cs, K.WHITE, true)
                    else
                        K.circle(bb, ax + cs / 2, ay + cs / 2, cs * 0.12, K.C.wood)
                    end
                end
            end end
            -- arrows of the path for the bottom player
            K.drawText(bb, "start ←", math.floor(cs * 0.22), x + L.ox + 4 * cs, y + L.oy + 2 * cs, cs * 2, cs * 0.5, COL[1])
            K.drawText(bb, "start ←", math.floor(cs * 0.22), x + L.ox + 4 * cs, y + L.oy + cs * 0.5, cs * 2, cs * 0.5, COL[2])
            for p = 1, 2 do
                for i = 1, NP do
                    local pos = s.pos[p][i]
                    if pos >= 1 and pos <= 14 then
                        local r, c = cell(p, pos)
                        local cx, cy = x + L.ox + (c - 0.5) * cs, y + L.oy + (r - 0.5) * cs
                        D.stone(K, bb, cx, cy, cs * 0.36, COL[p])
                        if legal[pos] and p == s.turn then D.mark(K, bb, cx, cy, cs * 0.46, K.C.yellow) end
                    end
                end
                -- waiting pile (left) and finished pile (right)
                local py = y + L.pool[p]
                local waiting, home = 0, 0
                for i = 1, NP do if s.pos[p][i] == 0 then waiting = waiting + 1 elseif s.pos[p][i] == 15 then home = home + 1 end end
                local r0 = cs * 0.3
                for k = 1, waiting do D.stone(K, bb, x + L.ox + r0 + (k - 1) * r0 * 1.7, py + cs * 0.5, r0, COL[p]) end
                if legal[0] and p == s.turn then K.border(bb, x + L.ox - 6, py + cs * 0.1, r0 * 1.7 * NP + 12, cs * 0.8, 5, K.C.yellow) end
                K.drawTextL(bb, string.format("home %d/7", home), math.floor(cs * 0.3), x + L.ox + cs * 6, py + cs * 0.3, COL[p], true)
                for k = 1, home do K.circle(bb, x + L.ox + cs * 6 + (k - 1) * cs * 0.28, py + cs * 0.85, cs * 0.12, COL[p]) end
            end
            -- the four coin-dice
            local dy = y + L.oy + 3 * cs + cs * 1.4
            if s.dice then
                for i = 1, 4 do
                    local dx = x + L.ox + (i - 1) * cs * 0.9 + cs * 0.1
                    K.poly(bb, { dx + cs * 0.35, dy, dx + cs * 0.7, dy + cs * 0.6, dx, dy + cs * 0.6 }, K.DARK)
                    if s.dice[i] == 1 then K.circle(bb, dx + cs * 0.35, dy + cs * 0.38, cs * 0.1, K.WHITE) end
                end
                K.drawTextL(bb, string.format("%s rolled %d", ctx.name(s.turn), s.roll), math.floor(cs * 0.32), x + L.ox + cs * 3.8, dy + cs * 0.1, COL[s.turn], true)
            end
            local m = ui.last
            if m and not m.pass and m[3] and m[3] <= 14 then
                local p = 3 - s.turn
                if ROSETTE[m[3]] then p = s.turn end
                local r, c = cell(p, m[3])
                K.border(bb, x + L.ox + (c - 1) * cs + 3, y + L.oy + (r - 1) * cs + 3, cs - 6, cs - 6, 4, K.C.purple)
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local L = layout(w, h)
            local ms = moves(s)
            local p = s.turn
            local c = math.floor((tx - L.ox) / L.cs) + 1
            local r = math.floor((ty - L.oy) / L.cs) + 1
            for _, m in ipairs(ms) do
                if m[2] == 0 then
                    local py = L.pool[p]
                    if ty >= py and ty <= py + L.cs and tx < L.ox + L.cs * 5.5 then return m end
                else
                    local mr, mc = cell(p, m[2])
                    if mr == r and mc == c then return m end
                end
            end
            -- tapping the destination works too
            for _, m in ipairs(ms) do
                if m[3] <= 14 then local mr, mc = cell(p, m[3]) if mr == r and mc == c then return m end end
            end
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ur", is_doc_only = false }
