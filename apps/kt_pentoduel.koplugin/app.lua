-- Pentomino Duel: twelve pentominoes, one 8×8 board. Take turns placing any piece that still fits; whoever places the last one wins.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 8
    local NAMES = { "F", "I", "L", "N", "P", "T", "U", "V", "W", "X", "Y", "Z" }
    local SHAPES = {
        { { 0, 1 }, { 0, 2 }, { 1, 0 }, { 1, 1 }, { 2, 1 } }, { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 } },
        { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 3, 1 } }, { { 0, 1 }, { 1, 1 }, { 2, 0 }, { 2, 1 }, { 3, 0 } },
        { { 0, 0 }, { 0, 1 }, { 1, 0 }, { 1, 1 }, { 2, 0 } }, { { 0, 0 }, { 0, 1 }, { 0, 2 }, { 1, 1 }, { 2, 1 } },
        { { 0, 0 }, { 0, 2 }, { 1, 0 }, { 1, 1 }, { 1, 2 } }, { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 2, 1 }, { 2, 2 } },
        { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 2, 1 }, { 2, 2 } }, { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, 2 }, { 2, 1 } },
        { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 2, 1 }, { 3, 1 } }, { { 0, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 }, { 2, 2 } },
    }
    -- all distinct orientations of each piece (normalised, sorted)
    local OR = {}
    for k, sh in ipairs(SHAPES) do
        OR[k] = {}
        local seen = {}
        for f = 0, 1 do for rot = 0, 3 do
            local pts = {}
            for _, p in ipairs(sh) do
                local r, c = p[1], f == 1 and -p[2] or p[2]
                for _ = 1, rot do r, c = c, -r end
                pts[#pts + 1] = { r, c }
            end
            local mr, mc = math.huge, math.huge
            for _, p in ipairs(pts) do mr, mc = math.min(mr, p[1]), math.min(mc, p[2]) end
            for _, p in ipairs(pts) do p[1], p[2] = p[1] - mr, p[2] - mc end
            table.sort(pts, function(a, b) return a[1] * 10 + a[2] < b[1] * 10 + b[2] end)
            local kk = ""
            local h, w = 0, 0
            for _, p in ipairs(pts) do kk = kk .. p[1] .. p[2]; h, w = math.max(h, p[1]), math.max(w, p[2]) end
            if not seen[kk] then seen[kk] = true; pts.h, pts.w = h + 1, w + 1; OR[k][#OR[k] + 1] = pts end
        end end
    end
    local function fits(b, o, r, c)
        if r < 1 or c < 1 or r + o.h - 1 > N or c + o.w - 1 > N then return false end
        for _, p in ipairs(o) do if b[(r + p[1] - 1) * N + c + p[2]] then return false end end
        return true
    end
    local function moves(s)
        local out = {}
        for k = 1, 12 do if not s.used[k] then
            for oi, o in ipairs(OR[k]) do
                for r = 1, N - o.h + 1 do for c = 1, N - o.w + 1 do
                    if fits(s.b, o, r, c) then out[#out + 1] = { k, oi, r, c } end
                end end
            end
        end end
        return out
    end
    local function place(b, m, v)
        for _, p in ipairs(OR[m[1]][m[2]]) do b[(m[3] + p[1] - 1) * N + m[4] + p[2]] = v end
    end
    local function play(s, m)
        local b, used = D.copy1(s.b), D.copy1(s.used)
        place(b, m, s.turn * 100 + m[1])
        used[m[1]] = s.turn
        return { b = b, used = used, turn = 3 - s.turn, last = m }
    end
    -- random legal placement: sample first, fall back to a full scan
    local function randomMove(b, used)
        local free = {}
        for k = 1, 12 do if not used[k] then free[#free + 1] = k end end
        if #free == 0 then return nil end
        for _ = 1, 80 do
            local k = free[math.random(#free)]
            local o = OR[k][math.random(#OR[k])]
            local r, c = math.random(N - o.h + 1), math.random(N - o.w + 1)
            if fits(b, o, r, c) then return k, o, r, c end
        end
        for _, k in ipairs(free) do for _, o in ipairs(OR[k]) do
            for r = 1, N - o.h + 1 do for c = 1, N - o.w + 1 do if fits(b, o, r, c) then return k, o, r, c end end end
        end end
    end
    local function playout(s, m)
        local b, used = D.copy1(s.b), D.copy1(s.used)
        place(b, m, true); used[m[1]] = true
        local p = 3 - s.turn
        while true do
            local k, o, r, c = randomMove(b, used)
            if not k then return 3 - p end
            for _, q in ipairs(o) do b[(r + q[1] - 1) * N + c + q[2]] = true end
            used[k] = true
            p = 3 - p
        end
    end
    local function ai(s, level)
        local ms = moves(s)
        D.shuffle(ms)
        local cand = {}
        for i = 1, math.min(#ms, ({ 12, 60, 150 })[level]) do cand[i] = { m = ms[i], w = 0, n = 0 } end
        local deadline = os.clock() + ({ 0.2, 1.2, 3 })[level]
        local it = 0
        repeat
            for _, c in ipairs(cand) do
                c.n = c.n + 1
                if playout(s, c.m) == s.turn then c.w = c.w + 1 end
            end
            it = it + 1
        until os.clock() > deadline and it >= 2
        local best, bv = cand[1], -1
        for _, c in ipairs(cand) do if c.w / c.n > bv then bv, best = c.w / c.n, c end end
        return best.m
    end
    -- UI: chosen piece and orientation persist between turns
    local pick, ori, ghost = nil, 1, nil
    local function layout(w, h)
        local pool = math.floor(h * 0.24)
        local gr = K.grid(w, h - pool, N, N)
        return gr, h - pool, pool
    end
    local function poolBox(w, top, pool, k)
        local cw = w / 6
        local row = math.floor((k - 1) / 6)
        return (k - 1) % 6 * cw, top + row * pool / 2, cw, pool / 2
    end
    -- the tray shows each piece lying down (wider than tall), so all fit at one bigger scale
    local function trayOri(k)
        for i, o in ipairs(OR[k]) do if o.w >= o.h then return i end end
        return 1
    end
    local COL = { K.C.blue, K.C.red }
    local LCOL = { K.C.lblue, K.C.lred }
    -- a damaged saved file must not stop the app from opening: ktduel resumes whatever it reads, so a bad
    -- saved game is dropped here for a new one, bad settings go back to defaults, the score keeps its readable counts
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okGrid(b, R, C, okv)
        if type(b) ~= "table" then return false end
        for r = 1, R do
            if type(b[r]) ~= "table" then return false end
            for c = 1, C do if not okv(b[r][c]) then return false end end
        end
        return true
    end
    local function fixSave(app, okGame)
        local st, bad = K.settings(app), false
        local function chk(k, ok) local v = st:readSetting(k) if v ~= nil and not ok(v) then st:delSetting(k); bad = true end end
        chk("mode", function(v) return okn(v, 1, 3) end)
        chk("level", function(v) return okn(v, 1, 3) end)
        for _, k in ipairs({ "score_cpu", "score_2p" }) do
            local v = st:readSetting(k)
            if v ~= nil then
                local t = type(v) == "table" and v or {}
                local f = { 0, 0, 0 }
                for i = 1, 3 do if okn(t[i], 0, 1e9) then f[i] = t[i] end end
                if type(v) ~= "table" or f[1] ~= v[1] or f[2] ~= v[2] or f[3] ~= v[3] then st:saveSetting(k, f); bad = true end
            end
        end
        chk("game", function(v) if type(v) ~= "table" or type(v.S) ~= "table" then return false end local ok, r = pcall(okGame, v.S) return ok and r end)
        if bad then st:flush() end
    end
    fixSave("pentoduel", function(s)
        if type(s.b) ~= "table" or type(s.used) ~= "table" or not okn(s.turn, 1, 2) then return false end
        for k, v in pairs(s.b) do
            if not okn(k, 1, N * N) or type(v) ~= "number" or not okn(math.floor(v / 100), 1, 2) or not okn(v % 100, 1, 12) then return false end
        end
        for k = 1, 12 do if s.used[k] ~= nil and s.used[k] ~= 1 and s.used[k] ~= 2 then return false end end
        local l = s.last
        if l == nil or (type(l) == "table" and l.pass == true) then return true end
        return type(l) == "table" and okn(l[1], 1, 12) and okn(l[2], 1, #OR[l[1]]) and okn(l[3], 1, N) and okn(l[4], 1, N)
    end)
    D.run{
        app = "pentoduel", title = "Pentomino Duel", color = K.C.orange, on_close = on_close, square = false,
        names = { "Blue", "Red" }, ai = ai,
        rules = "There is one shared set of the 12 pentominoes (shapes made of five squares). Take turns placing any unused piece — turned or flipped any way you like — onto the 8×8 board, without overlapping.\n\nThe board fills up fast. Whoever places the LAST piece that fits wins: if no remaining piece fits anywhere on your turn, you lose.\n\nPick a piece from the tray below the board, turn it with Rotate/Flip, tap the board to see where it would go, then tap the same spot again to place it.",
        buttons = function(ctx)
            return { { text = "Rotate ⟳", callback = function()
                if pick then
                    -- next orientation (rotations come in groups of 4 per side)
                    ori = ori % #OR[pick] + 1
                    ctx.redraw()
                end
            end }, { text = "Next shape", callback = function()
                local s = ctx.state()
                for i = 1, 12 do
                    local k = ((pick or 0) + i - 1) % 12 + 1
                    if not s.used[k] then pick, ori = k, trayOri(k) break end
                end
                ctx.redraw()
            end } }
        end,
        new = function() pick, ori, ghost = nil, 1, nil return { b = {}, used = {}, turn = 1 } end,
        moves = moves, play = play, over = function() return nil end,
        status = function(s)
            local n = 0
            for k = 1, 12 do if not s.used[k] then n = n + 1 end end
            return (pick and not s.used[pick] and ("piece " .. NAMES[pick] .. " · ") or "") .. n .. " pieces left"
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local gr, top, pool = layout(w, h)
            local cs = gr.cell
            if pick and s.used[pick] then pick, ghost = nil, nil end
            for r = 1, N do for c = 1, N do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
                local v = s.b[(r - 1) * N + c]
                if v then
                    local p = math.floor(v / 100)
                    K.fill(bb, ax, ay, cs, cs, COL[p])
                    K.border(bb, ax, ay, cs, cs, 2, K.WHITE)
                else
                    K.fill(bb, ax, ay, cs, cs, (r + c) % 2 == 0 and K.C.lyellow or K.WHITE)
                    K.border(bb, ax, ay, cs, cs, 1, K.LIGHT)
                end
            end end
            if s.last and not s.last.pass then
                for _, p in ipairs(OR[s.last[1]][s.last[2]]) do
                    local ax, ay = gr.xy(s.last[3] + p[1], s.last[4] + p[2])
                    K.drawText(bb, NAMES[s.last[1]], math.floor(cs * 0.4), x + ax, y + ay, cs, cs, K.WHITE, true)
                end
            end
            if ghost and pick and ctx.human(s.turn) then
                local o = OR[pick][ori]
                local ok = fits(s.b, o, ghost[1], ghost[2])
                for _, p in ipairs(o) do
                    local r, c = ghost[1] + p[1], ghost[2] + p[2]
                    if r >= 1 and r <= N and c >= 1 and c <= N then
                        local ax, ay = gr.xy(r, c)
                        K.fill(bb, x + ax + cs * 0.15, y + ay + cs * 0.15, cs * 0.7, cs * 0.7, ok and K.C.green or K.C.red)
                    end
                end
            end
            -- the tray
            for k = 1, 12 do
                local bx, by, bw, bh = poolBox(w, top, pool, k)
                bx, by = x + bx, y + by
                local used = s.used[k]
                if k == pick then K.fill(bb, bx + 2, by + 2, bw - 4, bh - 4, K.C.lyellow) end
                local o = (k == pick) and OR[k][ori] or OR[k][trayOri(k)]
                local u = math.floor(math.min((bw - 10) / 5, (bh - 10) / 3))           -- one scale for all
                u = math.floor(math.min(u, (bw - 10) / math.max(o.w, 1), (bh - 10) / math.max(o.h, 1))) -- turned upright
                local ox, oy = bx + (bw - u * o.w) / 2, by + (bh - u * o.h) / 2
                for _, p in ipairs(o) do
                    K.fill(bb, ox + p[2] * u, oy + p[1] * u, u - 2, u - 2, used and LCOL[used] or K.DARK)
                end
                if used then K.drawText(bb, "✕", math.floor(bh * 0.5), bx, by, bw, bh, COL[used], true) end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local gr, top, pool = layout(w, h)
            if ty >= top then
                for k = 1, 12 do
                    local bx, by, bw, bh = poolBox(w, top, pool, k)
                    if tx >= bx and tx < bx + bw and ty >= by and ty < by + bh and not s.used[k] then
                        if pick == k then ori = ori % #OR[k] + 1 else pick, ori = k, trayOri(k) end
                        return true
                    end
                end
                return
            end
            local r, c = gr.hit(tx, ty)
            if not r or not pick then return end
            local o = OR[pick][ori]
            local ar, ac = r - math.floor((o.h - 1) / 2), c - math.floor((o.w - 1) / 2)
            ar = math.max(1, math.min(N - o.h + 1, ar))
            ac = math.max(1, math.min(N - o.w + 1, ac))
            if ghost and ghost[1] == ar and ghost[2] == ac and fits(s.b, o, ar, ac) then
                ghost = nil
                return { pick, ori, ar, ac }
            end
            ghost = { ar, ac }
            return true
        end,
    }
end
