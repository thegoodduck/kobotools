-- International draughts on 10×10. Squares 0..99 = y*10 + x; only dark squares ((x + y) odd) are used.
-- Pieces: 1 white man, 2 white king, -1 black man, -2 black king, 0 empty. White starts at the bottom and moves up.
local E = {}
local DIAG = { { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }
function E.start()
    local b = {}
    for i = 0, 99 do b[i] = 0 end
    for y = 0, 9 do for x = 0, 9 do
        if (x + y) % 2 == 1 then
            if y <= 3 then b[y * 10 + x] = -1 elseif y >= 6 then b[y * 10 + x] = 1 end
        end
    end end
    return b
end
local function on(x, y) return x >= 0 and y >= 0 and x <= 9 and y <= 9 end
local function sgn(v) return v > 0 and 1 or (v < 0 and -1 or 0) end
-- captures for the piece at square s (side `me` = 1 or -1); appends { from, to, path, caps } to out
local function captures(b, s, me, out)
    local piece = b[s]
    local king = math.abs(piece) == 2
    local caps, path = {}, { s }
    local capd = {}
    b[s] = 0 -- the start square counts as empty during the sequence
    local function rec(cur)
        local cx, cy = cur % 10, math.floor(cur / 10)
        local found = false
        for _, d in ipairs(DIAG) do
            if king then
                local x, y = cx + d[1], cy + d[2]
                while on(x, y) and b[y * 10 + x] == 0 do x, y = x + d[1], y + d[2] end
                if on(x, y) then
                    local v = y * 10 + x
                    if sgn(b[v]) == -me and not capd[v] then
                        local lx, ly = x + d[1], y + d[2]
                        while on(lx, ly) and b[ly * 10 + lx] == 0 do
                            local l = ly * 10 + lx
                            found = true
                            capd[v] = true; caps[#caps + 1] = v; path[#path + 1] = l
                            rec(l)
                            capd[v] = nil; caps[#caps] = nil; path[#path] = nil
                            lx, ly = lx + d[1], ly + d[2]
                        end
                    end
                end
            else
                local x, y = cx + d[1], cy + d[2]
                local lx, ly = cx + 2 * d[1], cy + 2 * d[2]
                if on(lx, ly) then
                    local v, l = y * 10 + x, ly * 10 + lx
                    if sgn(b[v]) == -me and not capd[v] and b[l] == 0 then
                        found = true
                        capd[v] = true; caps[#caps + 1] = v; path[#path + 1] = l
                        rec(l)
                        capd[v] = nil; caps[#caps] = nil; path[#path] = nil
                    end
                end
            end
        end
        if not found and #caps > 0 then
            local p, c = {}, {}
            for i, v in ipairs(path) do p[i] = v end
            for i, v in ipairs(caps) do c[i] = v end
            out[#out + 1] = { from = s, to = cur, path = p, caps = c }
        end
    end
    rec(s)
    b[s] = piece
end
-- all legal moves for side me (1 white, -1 black): captures with the most pieces taken, else plain moves
function E.moves(b, me)
    local caps = {}
    for s = 0, 99 do if sgn(b[s]) == me then captures(b, s, me, caps) end end
    if #caps > 0 then
        local best = 0
        for _, m in ipairs(caps) do if #m.caps > best then best = #m.caps end end
        local out, seen = {}, {}
        for _, m in ipairs(caps) do
            if #m.caps == best then
                local cs = {}
                for i, v in ipairs(m.caps) do cs[i] = v end
                table.sort(cs)
                local k = m.from .. ":" .. m.to .. ":" .. table.concat(cs, ",")
                if not seen[k] then seen[k] = true; out[#out + 1] = m end
            end
        end
        return out, true
    end
    local out = {}
    local fwd = (me == 1) and -1 or 1
    for s = 0, 99 do
        local p = b[s]
        if sgn(p) == me then
            local x, y = s % 10, math.floor(s / 10)
            if math.abs(p) == 2 then
                for _, d in ipairs(DIAG) do
                    local nx, ny = x + d[1], y + d[2]
                    while on(nx, ny) and b[ny * 10 + nx] == 0 do
                        out[#out + 1] = { from = s, to = ny * 10 + nx, path = { s, ny * 10 + nx }, caps = {} }
                        nx, ny = nx + d[1], ny + d[2]
                    end
                end
            else
                for _, dx in ipairs({ -1, 1 }) do
                    local nx, ny = x + dx, y + fwd
                    if on(nx, ny) and b[ny * 10 + nx] == 0 then
                        out[#out + 1] = { from = s, to = ny * 10 + nx, path = { s, ny * 10 + nx }, caps = {} }
                    end
                end
            end
        end
    end
    return out, false
end
-- apply a move; returns the undo record
function E.apply(b, m)
    local p = b[m.from]
    local rec = { m = m, p = p, taken = {} }
    b[m.from] = 0
    for i, v in ipairs(m.caps) do rec.taken[i] = b[v]; b[v] = 0 end
    local y = math.floor(m.to / 10)
    if p == 1 and y == 0 then p = 2 elseif p == -1 and y == 9 then p = -2 end
    b[m.to] = p
    return rec
end
function E.undo(b, rec)
    local m = rec.m
    b[m.to] = 0
    for i, v in ipairs(m.caps) do b[v] = rec.taken[i] end
    b[m.from] = rec.p
end
-- score from white's point of view
function E.eval(b)
    local s = 0
    for i = 0, 99 do
        local p = b[i]
        if p ~= 0 then
            local y, x = math.floor(i / 10), i % 10
            local centre = (x >= 3 and x <= 6) and 3 or 0
            if p == 1 then s = s + 100 + (9 - y) * 3 + centre
            elseif p == -1 then s = s - 100 - y * 3 - centre
            elseif p == 2 then s = s + 320
            else s = s - 320 end
        end
    end
    return s
end
local WIN = 100000
local nodes
local function search(b, me, depth, alpha, beta, ply)
    nodes = nodes + 1
    local ms, isCap = E.moves(b, me)
    if #ms == 0 then return -WIN + ply end
    if depth <= 0 and (not isCap or depth <= -6) then return E.eval(b) * me end
    -- order: more captures first (shuffled at the root so equal moves vary)
    if ply == 0 then for i = #ms, 2, -1 do local j = math.random(i); ms[i], ms[j] = ms[j], ms[i] end end
    if #ms > 1 then table.sort(ms, function(a, c) return #a.caps > #c.caps end) end
    local best, bm = -math.huge, nil
    for _, m in ipairs(ms) do
        local r = E.apply(b, m)
        local v = -search(b, -me, depth - 1, -beta, -alpha, ply + 1)
        E.undo(b, r)
        if v > best then best, bm = v, m end
        if v > alpha then alpha = v end
        if alpha >= beta then break end
    end
    return best, bm
end
-- level 1..3
local DEPTHS = { 2, 4, 5 }
E.DEPTHS = DEPTHS
function E.choose(b, me, level)
    local ms = E.moves(b, me)
    if #ms == 0 then return nil end
    if #ms == 1 then return ms[1] end
    local depth = DEPTHS[level] or 3
    nodes = 0
    local _, m = search(b, me, depth, -math.huge, math.huge, 0)
    if level == 1 and math.random() < 0.3 then return ms[math.random(#ms)] end
    return m, nodes
end
return E
