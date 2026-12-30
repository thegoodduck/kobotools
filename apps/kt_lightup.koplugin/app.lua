-- Light Up: Akari: place bulbs to light every white cell; numbers count adjacent bulbs. Levels
-- ENGINE START
local LU_D = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }
-- random walls and one way to light the board (bulbs placed greedily)
local function luGen(N)
    local blk, sol = {}, {}
    for r = 1, N do blk[r], sol[r] = {}, {} for c = 1, N do blk[r][c] = math.random() < 0.18 end end
    local lit = {}
    local function light(r, c)
        for _, d in ipairs(LU_D) do
            local rr, cc = r, c
            while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not blk[rr][cc] do lit[rr * 100 + cc] = true; rr, cc = rr + d[1], cc + d[2] end
        end
    end
    local cells = {}
    for r = 1, N do for c = 1, N do if not blk[r][c] then cells[#cells + 1] = { r, c } end end end
    for i = #cells, 2, -1 do local j = math.random(i); cells[i], cells[j] = cells[j], cells[i] end
    for _, p in ipairs(cells) do if not lit[p[1] * 100 + p[2]] then sol[p[1]][p[2]] = true; light(p[1], p[2]) end end
    return blk, sol
end
local function luAdj(N, bulb, r, c)
    local n = 0
    for _, d in ipairs(LU_D) do if bulb[r + d[1]] and bulb[r + d[1]][c + d[2]] then n = n + 1 end end
    return n
end
-- does every white square get light from these bulbs?
local function luLit(N, blk, bulb)
    local lit = {}
    for r = 1, N do for c = 1, N do if bulb[r][c] and not blk[r][c] then
        lit[r * 100 + c] = true
        for _, d in ipairs(LU_D) do
            local rr, cc = r + d[1], c + d[2]
            while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not blk[rr][cc] do lit[rr * 100 + cc] = true; rr, cc = rr + d[1], cc + d[2] end
        end
    end end end
    for r = 1, N do for c = 1, N do if not blk[r][c] and not lit[r * 100 + c] then return false end end end
    return true
end
-- count bulb layouts for walls blk and wall numbers num (up to limit); also returns one that differs from avoid.
-- Squares are numbered i = (r-1)*N + c; each white square knows the squares it sees and its numbered walls.
local function luCount(N, blk, num, limit, avoid)
    local NN = N * N
    local white, vis, walls, wallsOf, need, have, adjOf = {}, {}, {}, {}, {}, {}, {}
    for r = 1, N do for c = 1, N do
        local i = (r - 1) * N + c
        if blk[r][c] then
            if num[r][c] then
                walls[#walls + 1] = i; need[i] = num[r][c]; have[i] = 0; adjOf[i] = {}
                for _, d in ipairs(LU_D) do
                    local rr, cc = r + d[1], c + d[2]
                    if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not blk[rr][cc] then table.insert(adjOf[i], (rr - 1) * N + cc) end
                end
            end
        else
            white[#white + 1] = i
            local v = { i }
            for _, d in ipairs(LU_D) do
                local rr, cc = r + d[1], c + d[2]
                while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not blk[rr][cc] do v[#v + 1] = (rr - 1) * N + cc; rr, cc = rr + d[1], cc + d[2] end
            end
            vis[i] = v
            wallsOf[i] = {}
            for _, d in ipairs(LU_D) do
                local rr, cc = r + d[1], c + d[2]
                if num[rr] and num[rr][cc] then table.insert(wallsOf[i], (rr - 1) * N + cc) end
            end
        end
    end end
    local bulb, no, litN = {}, {}, {}
    for i = 1, NN do litN[i] = 0 end
    local function canBulb(i)
        if bulb[i] or no[i] or litN[i] > 0 then return false end
        for _, w in ipairs(wallsOf[i]) do if have[w] >= need[w] then return false end end
        return true
    end
    local function numbersOk()
        for _, w in ipairs(walls) do
            local room = 0
            for _, j in ipairs(adjOf[w]) do if canBulb(j) then room = room + 1 end end
            if have[w] + room < need[w] then return false end
        end
        return true
    end
    local count, other = 0, nil
    local function rec()
        if not numbersOk() then return end
        -- the dark square with the fewest places a bulb could light it from
        local best, bestN
        for _, i in ipairs(white) do if litN[i] == 0 then
            local n = 0
            for _, j in ipairs(vis[i]) do if canBulb(j) then n = n + 1 end end
            if n == 0 then return end
            if not best or n < bestN then best, bestN = i, n; if n == 1 then break end end
        end end
        if not best then
            for _, w in ipairs(walls) do if have[w] ~= need[w] then return end end
            count = count + 1
            if avoid and not other then
                for _, i in ipairs(white) do
                    local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                    if (bulb[i] or false) ~= (avoid[r][c] or false) then
                        other = {}
                        for rr = 1, N do other[rr] = {} end
                        for _, j in ipairs(white) do if bulb[j] then other[math.floor((j - 1) / N) + 1][(j - 1) % N + 1] = true end end
                        break
                    end
                end
            end
            return
        end
        local opts = {}
        for _, j in ipairs(vis[best]) do if canBulb(j) then opts[#opts + 1] = j end end
        for k, j in ipairs(opts) do
            bulb[j] = true
            for _, x in ipairs(vis[j]) do litN[x] = litN[x] + 1 end
            for _, w in ipairs(wallsOf[j]) do have[w] = have[w] + 1 end
            rec()
            for _, x in ipairs(vis[j]) do litN[x] = litN[x] - 1 end
            for _, w in ipairs(wallsOf[j]) do have[w] = have[w] - 1 end
            bulb[j] = nil
            if count >= limit then break end
            -- the next branches have no bulb here (so no layout is counted twice)
            no[j] = true
        end
        for _, j in ipairs(opts) do no[j] = nil end
    end
    rec()
    return count, other
end
-- a puzzle with one answer: about 60% of walls numbered, then, where a second answer differs, a number on a
-- wall beside it or a new numbered wall on a square only it lights from, until only one answer is left
-- (a fresh board when neither can help)
local function luMake(N, budget)
    local t0 = os.clock()
    local blk, sol, num
    while true do
        blk, sol = luGen(N)
        num = {}
        for r = 1, N do num[r] = {} for c = 1, N do
            if blk[r][c] and math.random() < 0.6 then num[r][c] = luAdj(N, sol, r, c) end
        end end
        while true do
            local n, other = luCount(N, blk, num, 2, sol)
            if n == 1 then return blk, num, sol, true end
            if not other then break end
            local walls, seen = {}, {}
            for r = 1, N do for c = 1, N do if (other[r][c] or false) ~= (sol[r][c] or false) then
                for _, d in ipairs(LU_D) do
                    local rr, cc = r + d[1], c + d[2]
                    if blk[rr] and blk[rr][cc] and not num[rr][cc] and not seen[rr * 100 + cc] then
                        seen[rr * 100 + cc] = true; walls[#walls + 1] = { rr, cc }
                    end
                end
            end end end
            -- or wall up a square where only the second answer has a bulb, if the answer still lights everything
            for r = 1, N do for c = 1, N do if other[r][c] and not sol[r][c] then
                blk[r][c] = true
                if luLit(N, blk, sol) then walls[#walls + 1] = { r, c, true } end
                blk[r][c] = false
            end end end
            if #walls == 0 then break end
            local w = walls[math.random(#walls)]
            if w[3] then blk[w[1]][w[2]] = true end
            num[w[1]][w[2]] = luAdj(N, sol, w[1], w[2])
        end
        if os.clock() - t0 > budget then return blk, num, sol, false end
    end
end
-- every white square lit, no bulb lit by another, every number right
local function luSolved(N, blk, num, bulb)
    local lit = {}
    for r = 1, N do for c = 1, N do if bulb[r][c] then
        lit[r * 100 + c] = true
        for _, d in ipairs(LU_D) do
            local rr, cc = r + d[1], c + d[2]
            while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not blk[rr][cc] do
                lit[rr * 100 + cc] = true
                if bulb[rr][cc] then return false end
                rr, cc = rr + d[1], cc + d[2]
            end
        end
    end end end
    for r = 1, N do for c = 1, N do
        if not blk[r][c] and not lit[r * 100 + c] then return false end
        if num[r][c] and luAdj(N, bulb, r, c) ~= num[r][c] then return false end
    end end
    return true
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("lightup")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end
    -- rows of a saved grid: each nil (if allowed) or a table of { column = value } with good values
    local function okRows(rows, n, okv, needRow)
        if rows == nil and not needRow then return true end
        if type(rows) ~= "table" then return false end
        for r = 1, n do
            local row = rows[r]
            if row == nil then if needRow then return false end
            elseif type(row) ~= "table" then return false
            else for c, v in pairs(row) do if not okn(c, 1, n) or not okv(v) then return false end end end
        end
        return true
    end
    local function isBool(v) return type(v) == "boolean" end
    local function isTrue(v) return v == true end
    local N, blk, num, bulb, mark, G
    local function setup()
        N = math.min(10, 5 + math.floor(level / 2))
        -- walls and numbers with exactly one answer, so it can be reasoned out without guessing
        blk, num = luMake(N, 4)
        bulb, mark = {}, {}
        for r = 1, N do bulb[r], mark[r] = {}, {} end
    end
    local function litMap()
        local lit, clash = {}, false
        for r = 1, N do for c = 1, N do if bulb[r][c] then
            lit[r * 100 + c] = true
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                local rr, cc = r + d[1], c + d[2]
                while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not blk[rr][cc] do
                    lit[rr * 100 + cc] = true
                    if bulb[rr][cc] then clash = true end
                    rr, cc = rr + d[1], cc + d[2]
                end
            end
        end end end
        return lit, clash
    end
    local function adj(r, c) local n = 0 for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do if bulb[r + d[1]] and bulb[r + d[1]][c + d[2]] then n = n + 1 end end return n end
    local function solved() return luSolved(N, blk, num, bulb) end
    local function status() G.set(solved() and ("Level " .. level .. " lit up! → Next") or ("Level " .. level .. "  tap: bulb / dot / empty")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local lit = litMap()
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            if blk[r][c] then
                K.fill(bb, ax, ay, gr.cell, gr.cell, K.BLACK)
                if num[r][c] then K.drawText(bb, num[r][c], math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, adj(r, c) == num[r][c] and K.C.lime or K.WHITE, true) end
            else
                K.box(bb, ax, ay, gr.cell, gr.cell, lit[r * 100 + c] and K.C.lyellow or K.WHITE, K.GRAY, 1)
                if bulb[r][c] then K.circle(bb, ax + gr.cell / 2, ay + gr.cell * 0.45, gr.cell * 0.3, K.C.yellow); K.ring(bb, ax + gr.cell / 2, ay + gr.cell * 0.45, gr.cell * 0.3, K.C.orange, 4); K.fill(bb, ax + gr.cell * 0.4, ay + gr.cell * 0.7, gr.cell * 0.2, gr.cell * 0.14, K.DARK)
                elseif mark[r][c] then K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, 6, K.GRAY) end
            end
        end end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r or blk[r][c] then return end
        if bulb[r][c] then bulb[r][c] = nil; mark[r][c] = true elseif mark[r][c] then mark[r][c] = nil else bulb[r][c] = true end
        if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(solved())
    end
    setup()
    local U = K.undo(function() return { bulb, mark } end)
    G = K.game{ keep = { app = "lightup",
        get = function() if solved() then return nil end return { level = level, N = N, blk = blk, num = num, bulb = bulb, mark = mark } end,
        set = function(t)
            -- a damaged saved game is dropped for the new one: check everything before using any of it
            if t.level ~= level or t.N ~= N or type(t.blk) ~= "table" or #t.blk ~= N or type(t.bulb) ~= "table" or not okRows(t.blk, N, isBool) or not okRows(t.bulb, N, isTrue)
                or not okRows(t.mark, N, isTrue) or not okRows(t.num, N, function(v) return okn(v, 0, 4) end) then return false end
            N, blk, num, bulb, mark = t.N, t.blk, t.num or {}, t.bulb, t.mark or {}; for r = 1, N do num[r] = num[r] or {}; mark[r] = mark[r] or {}; bulb[r] = bulb[r] or {}; blk[r] = blk[r] or {} end end },
        title = "Light Up", color = K.C.yellow, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do bulb[r], mark[r] = {}, {} end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Light Up (Akari)", "Place light bulbs in white cells. A bulb lights its row and column until a black wall. Every white cell must be lit, and no bulb may shine on another bulb. A number on a wall says exactly how many bulbs touch it (up/down/left/right). Tap: bulb → dot (no bulb) → empty.") end } } } }
    status(); G.show()
end
