-- Hare and Hounds: three hounds that can't step back try to trap the hare; the hare tries to slip past them
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    -- points: 1 = left end, 2..10 = the 3×3 middle (column-major), 11 = right end
    -- column x (0..4), row y (0..2)
    local P = { { 0, 1 } }
    for c = 1, 3 do for r = 0, 2 do P[#P + 1] = { c, r } end end
    P[#P + 1] = { 4, 1 }
    local function id(c, r) if c == 0 then return 1 elseif c == 4 then return 11 end return 2 + (c - 1) * 3 + r end
    local ADJ = {}
    for i = 1, 11 do ADJ[i] = {} end
    local function link(a, b) ADJ[a][#ADJ[a] + 1] = b; ADJ[b][#ADJ[b] + 1] = a end
    for r = 0, 2 do link(1, id(1, r)); link(11, id(3, r)) end
    for c = 1, 3 do for r = 0, 2 do
        if r < 2 then link(id(c, r), id(c, r + 1)) end
        if c < 3 then link(id(c, r), id(c + 1, r)) end
    end end
    -- the diagonals through the centre
    for _, q in ipairs({ { 1, 0 }, { 3, 0 }, { 1, 2 }, { 3, 2 } }) do link(id(2, 1), id(q[1], q[2])) end
    local STALL = 10

    local function occupied(s, i)
        if s.hare == i then return true end
        for _, h in ipairs(s.hounds) do if h == i then return true end end
        return false
    end
    local cache = setmetatable({}, { __mode = "k" })
    local function moves(s)
        local ms = cache[s]
        if ms then return ms end
        ms = {}
        if s.turn == 1 then
            for k, h in ipairs(s.hounds) do
                for _, t in ipairs(ADJ[h]) do
                    -- hounds never move left (towards the left end)
                    if P[t][1] >= P[h][1] and not occupied(s, t) then ms[#ms + 1] = { k, h, t } end
                end
            end
        else
            for _, t in ipairs(ADJ[s.hare]) do if not occupied(s, t) then ms[#ms + 1] = { 0, s.hare, t } end end
        end
        cache[s] = ms
        return ms
    end
    local function minHound(s) local m = 9 for _, h in ipairs(s.hounds) do m = math.min(m, P[h][1]) end return m end
    local function over(s)
        -- the hare is past every hound: escaped
        if P[s.hare][1] < minHound(s) then return 2 end
        if s.stall >= STALL then return 2 end
        if s.ply >= 120 then return 2 end
        -- (no moves for the hare = trapped: handled by ktduel as a loss for the side to move)
    end
    local function play(s, m)
        local n = { hounds = { s.hounds[1], s.hounds[2], s.hounds[3] }, hare = s.hare, turn = 3 - s.turn, ply = s.ply + 1, stall = s.stall }
        if s.turn == 1 then
            n.hounds[m[1]] = m[3]
            n.stall = (P[m[3]][1] == P[m[2]][1]) and s.stall + 1 or 0
        else
            n.hare = m[3]
        end
        return n
    end
    local function eval(s)
        -- good for the hounds: hare far right, little room for the hare, hounds advanced
        local free = 0
        for _, t in ipairs(ADJ[s.hare]) do if not occupied(s, t) then free = free + 1 end end
        local adv = 0
        for _, h in ipairs(s.hounds) do adv = adv + P[h][1] end
        return (P[s.hare][1] - minHound(s)) * 40 - free * 25 + adv * 5 - s.stall * 8
    end
    local function newState() return { hounds = { 1, id(1, 0), id(1, 2) }, hare = 11, turn = 1, ply = 0, stall = 0 } end
    -- ENGINE END
    local function geom(w, h)
        local gap = math.floor(math.min((w - 120) / 4, (h - 120) / 2))
        local ox = math.floor((w - gap * 4) / 2)
        local oy = math.floor((h - gap * 2) / 2)
        return gap, ox, oy
    end
    local LINE = K.rgb(0x6A, 0x4A, 0x2A)
    D.run{
        app = "harehounds", title = "Hare and Hounds", color = K.rgb(0x7A, 0x55, 0x2E), on_close = on_close, square = false,
        names = { "Hounds", "Hare" }, ai = "ab", ai_time = { 0.3, 1, 2.5 }, ai_depth = { 2, 40, 40 }, noise = 40,
        rules = "Three hounds (blue) hunt one hare (red) on an 11-point board. The hounds move first; then the players take turns, one piece one step along a line to an empty point.\n\n• The hounds may move forwards (to the right) or up and down, never back to the left.\n• The hare may move in any direction.\n\nThe hounds win by trapping the hare so it can't move.\nThe hare wins by slipping past the hounds: being further left than all three of them. The hare also wins if the hounds make 10 up-and-down moves in a row (stalling), or after 120 moves.\n\nSetup… chooses who plays which side: \"you start\" makes you the hounds, \"computer starts\" makes you the hare. Tap a piece, then a point next to it.",
        new = newState,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s)
            local t = string.format("hare at column %d", P[s.hare][1] + 1)
            if s.stall > 0 then t = t .. string.format(" · stalling %d/%d", s.stall, STALL) end
            return t
        end,
        result_text = function(s, r, ctx)
            local why
            if r == 1 then why = "The hare is trapped"
            elseif s.stall >= STALL then why = "The hounds stalled: the hare wins"
            elseif s.ply >= 120 then why = "Time's up: the hare wins"
            else why = "The hare got away" end
            if ctx.mode() == 3 then return why .. "!" end
            return why .. (ctx.human(r) and " — you win! ★" or " — the computer wins.")
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local gap, ox, oy = geom(w, h)
            local function xy(i) return x + ox + P[i][1] * gap, y + oy + P[i][2] * gap end
            K.fill(bb, x, y, w, h, K.rgb(0xF2, 0xE6, 0xCC))
            for a = 1, 11 do for _, b in ipairs(ADJ[a]) do
                if a < b then local ax, ay = xy(a) local bx, by = xy(b) K.line(bb, ax, ay, bx, by, 5, LINE) end
            end end
            local dest = {}
            if ui.sel then for _, m in ipairs(moves(s)) do if m[2] == ui.sel then dest[m[3]] = true end end end
            local rad = math.floor(gap * 0.26)
            local last = ui.last
            for i = 1, 11 do
                local cx, cy = xy(i)
                K.circle(bb, cx, cy, math.floor(rad * 0.45), LINE)
                if last and not last.pass and (last[2] == i or last[3] == i) then K.circle(bb, cx, cy, rad + 10, K.C.purple, 5) end
                if dest[i] then K.circle(bb, cx, cy, math.floor(rad * 0.6), K.C.green) end
            end
            for _, hnd in ipairs(s.hounds) do
                local cx, cy = xy(hnd)
                if ui.sel == hnd then K.circle(bb, cx, cy, rad + 8, K.C.yellow) end
                K.circle(bb, cx, cy, rad, K.BLACK); K.circle(bb, cx, cy, rad - 5, K.C.blue)
                K.drawText(bb, "H", math.floor(rad * 0.9), cx - rad, cy - rad, 2 * rad, 2 * rad, K.WHITE, true)
            end
            local cx, cy = xy(s.hare)
            if ui.sel == s.hare then K.circle(bb, cx, cy, rad + 8, K.C.yellow) end
            K.circle(bb, cx, cy, rad, K.BLACK); K.circle(bb, cx, cy, rad - 5, K.C.red)
            K.drawText(bb, "♥", math.floor(rad * 0.9), cx - rad, cy - rad, 2 * rad, 2 * rad, K.WHITE, true)
            K.drawText(bb, "← the hare escapes this way", 26, x, y + oy + 2 * gap + rad + 20, w, 40, LINE)
        end,
        tap = function(s, ui, tx, ty, w, h)
            local gap, ox, oy = geom(w, h)
            local best, bd
            for i = 1, 11 do
                local d = (tx - ox - P[i][1] * gap) ^ 2 + (ty - oy - P[i][2] * gap) ^ 2
                if not bd or d < bd then best, bd = i, d end
            end
            if not best or bd > (gap * 0.5) ^ 2 then return end
            if ui.sel then
                for _, m in ipairs(moves(s)) do if m[2] == ui.sel and m[3] == best then ui.sel = nil return m end end
            end
            local mine = false
            if s.turn == 1 then for _, hnd in ipairs(s.hounds) do if hnd == best then mine = true end end
            else mine = s.hare == best end
            ui.sel = mine and best or nil
            return true
        end,
    }
end
