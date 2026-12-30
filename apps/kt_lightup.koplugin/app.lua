-- Light Up: Akari: place bulbs to light every white cell; numbers count adjacent bulbs. Levels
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
        blk, num, bulb, mark = {}, {}, {}, {}
        for r = 1, N do blk[r], num[r], bulb[r], mark[r] = {}, {}, {}, {} for c = 1, N do blk[r][c] = math.random() < 0.18 end end
        -- place a valid bulb solution greedily to derive the numbers
        local sol = {}
        for r = 1, N do sol[r] = {} end
        local lit = {}
        local function light(r, c)
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                local rr, cc = r, c
                while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not blk[rr][cc] do lit[rr * 100 + cc] = true; rr, cc = rr + d[1], cc + d[2] end
            end
        end
        local cells = {}
        for r = 1, N do for c = 1, N do if not blk[r][c] then cells[#cells + 1] = { r, c } end end end
        K.shuffle(cells)
        for _, p in ipairs(cells) do if not lit[p[1] * 100 + p[2]] then sol[p[1]][p[2]] = true; light(p[1], p[2]) end end
        for r = 1, N do for c = 1, N do
            if blk[r][c] and math.random() < 0.6 then
                local n = 0
                for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do if sol[r + d[1]] and sol[r + d[1]][c + d[2]] then n = n + 1 end end
                num[r][c] = n
            end
        end end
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
    local function solved()
        local lit, clash = litMap()
        if clash then return false end
        for r = 1, N do for c = 1, N do
            if not blk[r][c] and not lit[r * 100 + c] then return false end
            if num[r][c] and adj(r, c) ~= num[r][c] then return false end
        end end
        return true
    end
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
