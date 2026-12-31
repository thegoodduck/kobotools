-- Masyu: Pearl loop puzzle: draw one loop through every pearl, turning on black pearls and going straight through white ones
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("masyu")
    local SIZES = { 6, 7, 8 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8" }
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    -- a damaged tally keeps what is readable
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, math.huge) then solved[i] = 0 end end
    local N, pearls, h, v, x, done, G
    -- h[r][c]: line from cell (r,c) to (r,c+1); v[r][c]: from (r,c) to (r+1,c); 1 = line, 2 = marked "no line"

    -- ENGINE START (rules, generator and win check; test.lua loads this part with N, level, pearls, h, v and K set)
    -- ---------------------------------------------------------------- puzzle generator
    -- every place a pearl fits on the loop H, V (edges as true): returns the list and how many cells it visits
    local function pearlsOf(H, V)
        -- per point: its two loop directions
        local function dirs(r, c)
            local d = {}
            if c > 1 and H[r][c - 1] then d[#d + 1] = "W" end
            if c < N and H[r][c] then d[#d + 1] = "E" end
            if r > 1 and V[r - 1][c] then d[#d + 1] = "N" end
            if r < N and V[r][c] then d[#d + 1] = "S" end
            return d
        end
        local function straight(r, c)
            local d = dirs(r, c)
            if #d ~= 2 then return nil end
            return (d[1] == "W" and d[2] == "E") or (d[1] == "N" and d[2] == "S")
        end
        local STEP = { N = { -1, 0 }, S = { 1, 0 }, W = { 0, -1 }, E = { 0, 1 } }
        local cand = {}
        local cells = 0
        for r = 1, N do for c = 1, N do
            local d = dirs(r, c)
            if #d == 2 then
                cells = cells + 1
                local s = straight(r, c)
                if s then
                    -- white: straight here, turning on at least one side
                    local turnSide = false
                    for _, k in ipairs(d) do
                        local nr, nc = r + STEP[k][1], c + STEP[k][2]
                        if straight(nr, nc) == false then turnSide = true end
                    end
                    if turnSide then cand[#cand + 1] = { r, c, "w" } end
                else
                    -- black: a turn here, going straight on through the next cell on both legs
                    local ok = true
                    for _, k in ipairs(d) do
                        local nr, nc = r + STEP[k][1], c + STEP[k][2]
                        if straight(nr, nc) ~= true then ok = false end
                    end
                    if ok then cand[#cand + 1] = { r, c, "b" } end
                end
            end
        end end
        return cand, cells
    end
    -- A random blob of blocks on an (N-1)×(N-1) grid with no holes and no corner-only touches; its outline
    -- runs through the centres of the N×N cells: that is the loop. Pearls go where the loop allows them.
    local function generate()
        local M = N - 1
        for _ = 1, 50 do
            local blk = {}
            for r = 1, M do blk[r] = {} end
            local function at(r, c) return r >= 1 and r <= M and c >= 1 and c <= M and blk[r][c] end
            local function pinch(r, c) -- would filling (r,c) make two blocks meet only at a corner?
                for _, d in ipairs({ { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }) do
                    if at(r + d[1], c + d[2]) and not at(r + d[1], c) and not at(r, c + d[2]) then return true end
                end
                -- filling also must not create a pinch between two existing neighbours diagonally around (r,c)
                return false
            end
            local function holes()
                -- every empty block must reach the border through empty blocks
                local seen, stack = {}, {}
                for r = 0, M + 1 do seen[r] = {} end
                local function push(r, c)
                    if r < 0 or r > M + 1 or c < 0 or c > M + 1 or seen[r][c] or at(r, c) then return end
                    seen[r][c] = true; stack[#stack + 1] = { r, c }
                end
                push(0, 0)
                while #stack > 0 do local p = table.remove(stack) push(p[1] + 1, p[2]); push(p[1] - 1, p[2]); push(p[1], p[2] + 1); push(p[1], p[2] - 1) end
                for r = 1, M do for c = 1, M do if not blk[r][c] and not seen[r][c] then return true end end end
                return false
            end
            local function pinchAny()
                for r = 1, M - 1 do for c = 1, M - 1 do
                    local a, b, cc, d = at(r, c), at(r, c + 1), at(r + 1, c), at(r + 1, c + 1)
                    if (a and d and not b and not cc) or (b and cc and not a and not d) then return true end
                end end
                return false
            end
            local target = math.floor(M * M * (0.42 + math.random() * 0.12))
            local count = 1
            blk[math.random(M)][math.random(M)] = true
            local tries = 0
            while count < target and tries < 20000 do
                tries = tries + 1
                local r, c = math.random(M), math.random(M)
                local nb = (at(r - 1, c) and 1 or 0) + (at(r + 1, c) and 1 or 0) + (at(r, c - 1) and 1 or 0) + (at(r, c + 1) and 1 or 0)
                -- prefer cells touching just one block: a snakier outline has more turns, so more places for pearls
                local keen = nb == 1 or (nb == 2 and math.random() < 0.35) or (nb >= 3 and math.random() < 0.1)
                if not blk[r][c] and nb > 0 and keen and not pinch(r, c) then
                    blk[r][c] = true
                    if pinchAny() or holes() then blk[r][c] = nil else count = count + 1 end
                end
            end
            -- the outline: an edge between cells (lattice points) is on the loop when exactly one adjacent block is filled
            local H, V = {}, {}
            for r = 1, N do H[r], V[r] = {}, {} end
            for r = 1, N do for c = 1, N - 1 do
                -- horizontal edge from point (r,c) to (r,c+1): blocks above (r-1,c) and below (r,c)
                if (at(r - 1, c) and true or false) ~= (at(r, c) and true or false) then H[r][c] = true end
            end end
            for r = 1, N - 1 do for c = 1, N do
                if (at(r, c - 1) and true or false) ~= (at(r, c) and true or false) then V[r][c] = true end
            end end
            local cand, cells = pearlsOf(H, V)
            if cells >= N * 2 and #cand >= N then return cand end
        end
    end

    -- ---------------------------------------------------------------- solver
    -- Counts the loops that satisfy the pearls P (stops at `limit`), deciding each cell's right and down
    -- edges in reading order. Returns the count, or nil when it gave up after maxNodes steps.
    local wantSol -- set to a table to have countSolutions add each answer it finds to it ({ h, v } with true edges)
    local function countSolutions(P, limit, maxNodes)
        local R, Dn = {}, {}
        for r = 1, N do R[r], Dn[r] = {}, {} end
        local parent = {}
        local function find(a) while parent[a] ~= a do a = parent[a] end return a end -- no path compression: links are undone
        local nodes, found = 0, 0
        local closed = false
        local lastCell = {} -- pearls to check once this cell is decided
        for r = 1, N do for c = 1, N do
            if P[r][c] then
                local lr, lc = r < N and r + 1 or r, r < N and c or (c < N and c + 1 or c)
                local k = (lr - 1) * N + lc
                lastCell[k] = lastCell[k] or {}
                table.insert(lastCell[k], { r, c })
            end
        end end
        local function edges(r, c) -- W, E, N, S of a decided cell
            return c > 1 and R[r][c - 1] or false, c < N and R[r][c] or false, r > 1 and Dn[r - 1][c] or false, r < N and Dn[r][c] or false
        end
        local function straightAt(r, c)
            local w, e, n, s = edges(r, c)
            return (w and e) or (n and s)
        end
        local function turnAt(r, c)
            local w, e, n, s = edges(r, c)
            local d = (w and 1 or 0) + (e and 1 or 0) + (n and 1 or 0) + (s and 1 or 0)
            return d == 2 and not ((w and e) or (n and s))
        end
        local function legsOk(r, c)
            local w, e, n, s = edges(r, c)
            if P[r][c] == "b" then
                if w and not straightAt(r, c - 1) then return false end
                if e and not straightAt(r, c + 1) then return false end
                if n and not straightAt(r - 1, c) then return false end
                if s and not straightAt(r + 1, c) then return false end
                return true
            end
            if w then return turnAt(r, c - 1) or turnAt(r, c + 1) end
            return turnAt(r - 1, c) or turnAt(r + 1, c)
        end
        local function rec(idx)
            nodes = nodes + 1
            if nodes > maxNodes then return true end -- give up
            if idx > N * N then
                if closed then
                    found = found + 1
                    if wantSol then
                        local a = { h = {}, v = {} }
                        for rr = 1, N do
                            a.h[rr], a.v[rr] = {}, {}
                            for cc = 1, N do a.h[rr][cc] = R[rr][cc] or nil; a.v[rr][cc] = Dn[rr][cc] or nil end
                        end
                        wantSol[#wantSol + 1] = a
                    end
                end
                return found >= limit
            end
            local r, c = math.floor((idx - 1) / N) + 1, (idx - 1) % N + 1
            local w = c > 1 and R[r][c - 1] or false
            local n = r > 1 and Dn[r - 1][c] or false
            local have = (w and 1 or 0) + (n and 1 or 0)
            local p = P[r][c]
            for opt = 0, 3 do
                local e, s = opt % 2 == 1, opt >= 2
                local ok = true
                if e and c == N then ok = false end
                if s and r == N then ok = false end
                local deg = have + (e and 1 or 0) + (s and 1 or 0)
                if ok and deg ~= 0 and deg ~= 2 then ok = false end
                if ok and closed and (e or s) then ok = false end -- once the loop is closed nothing new may start
                if ok and p then
                    if deg ~= 2 then ok = false
                    elseif p == "b" and ((w and e) or (n and s)) then ok = false
                    elseif p == "w" and not ((w and e) or (n and s)) then ok = false end
                end
                if ok then
                    R[r][c], Dn[r][c] = e, s
                    local me = (r - 1) * N + c
                    -- join the loop pieces; joining a piece to itself closes the loop (allowed once)
                    local saved = {}
                    local closing = false
                    local function join(a, b)
                        parent[a] = parent[a] or a
                        parent[b] = parent[b] or b
                        local ra, rb = find(a), find(b)
                        if ra == rb then closing = true return end
                        saved[#saved + 1] = { ra, parent[ra] }
                        parent[ra] = rb
                    end
                    parent[me] = parent[me] or me
                    -- (the left and up edges were joined when the cells before decided them)
                    if e then join(me, me + 1) end
                    if s then join(me, me + N) end
                    do
                        local wasClosed = closed
                        if closing then closed = true end
                        local good = true
                        for _, q in ipairs(lastCell[me] or {}) do if not legsOk(q[1], q[2]) then good = false break end end
                        if good and rec(idx + 1) then
                            for i = #saved, 1, -1 do parent[saved[i][1]] = saved[i][2] end
                            closed = wasClosed
                            R[r][c], Dn[r][c] = nil, nil
                            return true
                        end
                        closed = wasClosed
                    end
                    for i = #saved, 1, -1 do parent[saved[i][1]] = saved[i][2] end
                    R[r][c], Dn[r][c] = nil, nil
                end
            end
            return false
        end
        rec(1)
        if nodes > maxNodes then return nil end
        return found
    end
    -- a puzzle with exactly one answer: start from every possible pearl, then drop pearls while it stays unique
    local function makePuzzle()
        local clock = os.clock
        local t0 = clock()
        local budget = ({ 1.5, 3, 6 })[level]
        local best
        -- keep looking past the budget (up to four times it) rather than hand out a puzzle with several answers
        while clock() - t0 < budget * 4 do
            local cand = generate()
            if not cand then goto continue end
            local P
            local function place()
                P = {}
                for r = 1, N do P[r] = {} end
                for _, q in ipairs(cand) do P[q[1]][q[2]] = q[3] end
            end
            place()
            wantSol = {}
            local n = countSolutions(P, 2, 60000)
            -- two loops fit: take the one with more room for pearls (every pearl so far fits it too) and put
            -- in all of its pearls; this rules out the other one, so a few rounds usually leave one answer
            for _ = 1, 10 do
                if n ~= 2 then break end
                local more, most = nil, #cand
                for _, a in ipairs(wantSol) do
                    local c2 = pearlsOf(a.h, a.v)
                    if #c2 > most then more, most = c2, #c2 end
                end
                if not more then break end
                cand = more
                place()
                wantSol = {}
                n = countSolutions(P, 2, 60000)
            end
            wantSol = nil
            if not best then best = P end
            if n == 1 then
                best = P
                K.shuffle(cand)
                for _, q in ipairs(cand) do
                    if clock() - t0 > budget then break end
                    P[q[1]][q[2]] = nil
                    if countSolutions(P, 2, 20000) ~= 1 then P[q[1]][q[2]] = q[3] end
                end
                return P, true
            end
            ::continue::
        end
        return best, false
    end
    local function newPuzzle()
        N = SIZES[level]
        pearls = makePuzzle()
        h, v = {}, {}
        for r = 1, N do h[r], v[r] = {}, {} end
        done = false
    end

    -- ---------------------------------------------------------------- checking
    local function deg(r, c)
        local n = 0
        if c > 1 and h[r][c - 1] == 1 then n = n + 1 end
        if c < N and h[r][c] == 1 then n = n + 1 end
        if r > 1 and v[r - 1][c] == 1 then n = n + 1 end
        if r < N and v[r][c] == 1 then n = n + 1 end
        return n
    end
    local function lineDirs(r, c)
        return { W = c > 1 and h[r][c - 1] == 1, E = c < N and h[r][c] == 1, N = r > 1 and v[r - 1][c] == 1, S = r < N and v[r][c] == 1 }
    end
    local function isStraight(r, c) local d = lineDirs(r, c) return (d.W and d.E) or (d.N and d.S) end
    local function isTurn(r, c) return deg(r, c) == 2 and not isStraight(r, c) end
    -- problems: cells with a branch, broken pearls; nil = nothing wrong so far
    local function pearlOk(r, c)
        local p = pearls[r][c]
        if deg(r, c) ~= 2 then return nil end
        local d = lineDirs(r, c)
        if p == "b" then
            if isStraight(r, c) then return false end
            for k, on in pairs(d) do
                if on then
                    local nr, nc = r + ({ N = -1, S = 1, W = 0, E = 0 })[k], c + ({ N = 0, S = 0, W = -1, E = 1 })[k]
                    if deg(nr, nc) == 2 and not isStraight(nr, nc) then return false end
                    if deg(nr, nc) < 2 then return nil end
                end
            end
            return true
        else
            if not isStraight(r, c) then return false end
            local any, unknown = false, false
            for k, on in pairs(d) do
                if on then
                    local nr, nc = r + ({ N = -1, S = 1, W = 0, E = 0 })[k], c + ({ N = 0, S = 0, W = -1, E = 1 })[k]
                    if deg(nr, nc) < 2 then unknown = true elseif isTurn(nr, nc) then any = true end
                end
            end
            if any then return true end
            if unknown then return nil end
            return false
        end
    end
    local function checkSolved()
        local segs, start = 0, nil
        for r = 1, N do for c = 1, N do
            local d = deg(r, c)
            if d ~= 0 and d ~= 2 then return false end
            if d == 2 and not start then start = { r, c } end
            if c < N and h[r][c] == 1 then segs = segs + 1 end
            if r < N and v[r][c] == 1 then segs = segs + 1 end
            if pearls[r][c] and pearlOk(r, c) ~= true then return false end
        end end
        if not start then return false end
        -- one loop: walk it and count its steps
        local r, c, pr, pc, steps = start[1], start[2], nil, nil, 0
        repeat
            local d = lineDirs(r, c)
            local nr, nc
            for k, on in pairs(d) do
                if on then
                    local tr, tc = r + ({ N = -1, S = 1, W = 0, E = 0 })[k], c + ({ N = 0, S = 0, W = -1, E = 1 })[k]
                    if not (tr == pr and tc == pc) then nr, nc = tr, tc break end
                end
            end
            if not nr then return false end
            pr, pc, r, c = r, c, nr, nc
            steps = steps + 1
        until (r == start[1] and c == start[2]) or steps > segs
        return steps == segs
    end
    -- ENGINE END

    -- the answer, for hints (worked out when first asked for)
    local answer
    local function solveNow()
        if answer and answer.pearls == pearls then return answer end
        wantSol = {}
        countSolutions(pearls, 1, 2000000)
        local a = wantSol[1]
        wantSol = nil
        if a then a.pearls = pearls end
        answer = a
        return a
    end

    -- ---------------------------------------------------------------- drawing & input
    local function geom(w, hh)
        local cell = math.floor(math.min(w - 20, hh - 20) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((hh - cell * N) / 2)
    end
    local function status()
        if done then G.set("Solved! ★  New puzzle for another") return end
        local n = 0
        for r = 1, N do for c = 1, N do if pearls[r][c] then n = n + 1 end end end
        G.set(string.format("%s · %d pearls · solved %d", LEVELS[level], n, solved[level]))
    end
    local function paint(bb, x0, y0, w, hh)
        local cell, ox, oy = geom(w, hh)
        K.fill(bb, x0, y0, w, hh, K.WHITE)
        local function ctr(r, c) return x0 + ox + math.floor((c - 0.5) * cell), y0 + oy + math.floor((r - 0.5) * cell) end
        for i = 0, N do
            K.fill(bb, x0 + ox + i * cell, y0 + oy, 2, N * cell, K.rgb(0xC8, 0xC8, 0xC8))
            K.fill(bb, x0 + ox, y0 + oy + i * cell, N * cell, 2, K.rgb(0xC8, 0xC8, 0xC8))
        end
        local rad = math.floor(cell * 0.3)
        for r = 1, N do for c = 1, N do
            local p = pearls[r][c]
            local cx, cy = ctr(r, c)
            if p then
                local bad = not done and (deg(r, c) > 2 or pearlOk(r, c) == false)
                if bad then K.circle(bb, cx, cy, rad + 8, K.C.red) end
                if p == "b" then
                    K.circle(bb, cx, cy, rad, K.BLACK)
                else
                    K.circle(bb, cx, cy, rad, K.BLACK)
                    K.circle(bb, cx, cy, rad - 5, K.WHITE)
                end
            elseif deg(r, c) > 2 then
                K.circle(bb, cx, cy, math.floor(cell * 0.16), K.C.red)
            end
        end end
    
        local lw = math.max(8, math.floor(cell / 9))
        local lc = done and K.C.green or K.C.blue
        for r = 1, N do for c = 1, N do
            local cx, cy = ctr(r, c)
            if c < N then
                if h[r][c] == 1 then K.fill(bb, cx - lw / 2, cy - lw / 2, cell + lw, lw, lc)
                elseif h[r][c] == 2 then K.drawText(bb, "×", math.floor(cell * 0.42), cx + math.floor(cell / 2) - 25, cy - 25, 50, 50, K.C.red, true) end
            end
            if r < N then
                if v[r][c] == 1 then K.fill(bb, cx - lw / 2, cy - lw / 2, lw, cell + lw, lc)
                elseif v[r][c] == 2 then K.drawText(bb, "×", math.floor(cell * 0.42), cx - 25, cy + math.floor(cell / 2) - 25, 50, 50, K.C.red, true) end
            end
        end end
    end
    -- nearest edge to the tap: returns "h"/"v", r, c
    local function edgeAt(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        local fx, fy = (tx - ox) / cell + 0.5, (ty - oy) / cell + 0.5 -- in cell-centre units, centres at integers
        local best, bd
        local rr, cc = math.floor(fy), math.floor(fx)
        for r = rr - 1, rr + 1 do for c = cc - 1, cc + 1 do
            if r >= 1 and r <= N and c >= 1 and c < N then
                local d = (fx - (c + 0.5)) ^ 2 + (fy - r) ^ 2
                if not bd or d < bd then best, bd = { "h", r, c }, d end
            end
            if r >= 1 and r < N and c >= 1 and c <= N then
                local d = (fx - c) ^ 2 + (fy - (r + 0.5)) ^ 2
                if not bd or d < bd then best, bd = { "v", r, c }, d end
            end
        end end
        if best and bd <= 0.36 then return best end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        st:saveSetting("game", not done and { N = N, pearls = pearls, h = h, v = v } or nil)
        st:flush()
    end
    local function toggle(e, mark)
        if done or not e then return end
        local t = e[1] == "h" and h or v
        local cur = t[e[2]][e[3]]
        local want = mark and 2 or 1
        if cur == want then t[e[2]][e[3]] = nil else t[e[2]][e[3]] = want end
        if checkSolved() then
            done = true
            solved[level] = solved[level] + 1
        end
        save(); status(); G.redraw()
    end
    -- restore an unfinished puzzle
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okRows(rows, n, okv)
        if rows == nil then return true end
        if type(rows) ~= "table" then return false end
        for r = 1, n do
            local row = rows[r]
            if row ~= nil then
                if type(row) ~= "table" then return false end
                for c, x in pairs(row) do if not okn(c, 1, n) or not okv(x) then return false end end
            end
        end
        return true
    end
    local function okSaved(t)
        if type(t) ~= "table" or type(t.pearls) ~= "table" then return false end
        local okN = false
        for _, z in ipairs(SIZES) do if t.N == z then okN = true end end
        local function line(x) return x == 1 or x == 2 end
        return okN and okRows(t.pearls, t.N, function(x) return x == "b" or x == "w" end) and okRows(t.h, t.N, line) and okRows(t.v, t.N, line)
    end
    if okSaved(saved) then
        N, pearls, h, v, done = saved.N, saved.pearls, saved.h or {}, saved.v or {}, false
        for r = 1, N do pearls[r] = pearls[r] or {}; h[r] = h[r] or {}; v[r] = v[r] or {} end
    else
        newPuzzle()
    end
    -- making a unique puzzle takes a moment on the Kobo (up to a few seconds for 8×8): say so first
    local function fresh()
        local UIManager = require("ui/uimanager")
        local InfoMessage = require("ui/widget/infomessage")
        local m = InfoMessage:new{ text = "Making a puzzle…" }
        UIManager:show(m)
        UIManager:forceRePaint()
        newPuzzle()
        UIManager:close(m)
        save(); status(); G.redraw(true)
    end
    G = K.game{ title = "Masyu", color = K.rgb(0x2A, 0x2A, 0x2A), square = true, paint = paint, on_close = on_close,
        tap = function(tx, ty) toggle(edgeAt(tx, ty), false) end,
        hold = function(tx, ty) toggle(edgeAt(tx, ty), true) end,
        rows = {
        { { text = "New puzzle", callback = function() fresh() end },
          { text = "Size…", callback = function()
            K.choose("Puzzle size", LEVELS, function(i) level = i; fresh() end)
          end },
          { text = "Hint", callback = function()
            if done then return end
            local a = solveNow()
            if not a then return K.info("No hint for this one, sorry.") end
            -- first a wrong line to take away, else a missing one to add
            for pass = 1, 2 do
                for r = 1, N do for c = 1, N do
                    for _, t in ipairs({ { h, a.h }, { v, a.v } }) do
                        local mine, right = t[1][r][c] == 1, t[2][r][c] == true
                        if pass == 1 and mine and not right then t[1][r][c] = nil; save(); status(); G.redraw(); return K.info("That line was wrong: taken away.", 2) end
                        if pass == 2 and right and not mine then
                            t[1][r][c] = 1
                            if checkSolved() then done = true; solved[level] = solved[level] + 1 end
                            save(); status(); G.redraw(); return
                        end
                    end
                end end
            end
          end },
          { text = "Clear lines", callback = function()
            if done then return end
            for r = 1, N do h[r], v[r] = {}, {} end
            save(); status(); G.redraw(true)
          end } } } }
    status(); G.show()
end
