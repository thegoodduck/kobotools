-- Microbes: grow into a neighbouring square or jump two; landing converts every enemy cell around you. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 7
    local BLOCK = 3
    local LAYOUTS = {
        none = {},
        cross = { { 3, 4 }, { 4, 3 }, { 4, 5 }, { 5, 4 } },
        pillars = { { 3, 3 }, { 3, 5 }, { 5, 3 }, { 5, 5 } },
        walls = { { 2, 4 }, { 4, 2 }, { 4, 6 }, { 6, 4 }, { 4, 4 } },
    }
    local function onBoard(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local cache = setmetatable({}, { __mode = "k" })
    -- moves for side p (clones de-duplicated by destination); each { fr, fc, tr, tc, jump = bool, gain = converted }
    local function movesFor(b, p, all)
        local out, cloneAt = {}, {}
        for r = 1, N do for c = 1, N do
            if b[r][c] == p then
                for dr = -2, 2 do for dc = -2, 2 do
                    local tr, tc = r + dr, c + dc
                    if (dr ~= 0 or dc ~= 0) and onBoard(tr, tc) and b[tr][tc] == 0 then
                        local jump = math.abs(dr) == 2 or math.abs(dc) == 2
                        if not jump and not all and cloneAt[tr * 16 + tc] then
                            -- same result as another clone
                        else
                            if not jump then cloneAt[tr * 16 + tc] = true end
                            local gain = 0
                            for er = -1, 1 do for ec = -1, 1 do
                                local nr, nc = tr + er, tc + ec
                                if onBoard(nr, nc) and b[nr][nc] == 3 - p then gain = gain + 1 end
                            end end
                            out[#out + 1] = { r, c, tr, tc, jump = jump, gain = gain }
                        end
                    end
                end end
            end
        end end
        return out
    end
    local function moves(s)
        local ms = cache[s]
        if not ms then ms = movesFor(s.b, s.turn); cache[s] = ms end
        return ms
    end
    local function count(b)
        local n = { 0, 0, [0] = 0 }
        for r = 1, N do for c = 1, N do local v = b[r][c] if v ~= BLOCK then n[v] = n[v] + 1 end end end
        return n
    end
    -- final counts: when the side to move is stuck, the other side takes the empty squares
    local function finalCount(s)
        local n = count(s.b)
        if #moves(s) == 0 then n[3 - s.turn] = n[3 - s.turn] + n[0] end
        return n
    end
    local function over(s)
        local n = count(s.b)
        if n[1] == 0 then return 2 end
        if n[2] == 0 then return 1 end
        if n[0] == 0 or #moves(s) == 0 then
            local f = finalCount(s)
            if f[1] == f[2] then return 0 end
            return f[1] > f[2] and 1 or 2
        end
        if s.ply >= 400 then return n[1] > n[2] and 1 or (n[2] > n[1] and 2 or 0) end
    end
    local function play(s, m)
        local b = D.copy(s.b)
        local p = s.turn
        b[m[3]][m[4]] = p
        if m.jump then b[m[1]][m[2]] = 0 end
        for er = -1, 1 do for ec = -1, 1 do
            local nr, nc = m[3] + er, m[4] + ec
            if onBoard(nr, nc) and b[nr][nc] == 3 - p then b[nr][nc] = p end
        end end
        return { b = b, turn = 3 - p, ply = s.ply + 1 }
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 20, h - 20) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local COL = { K.C.blue, K.C.red }
    local LIGHT = { K.C.lblue, K.C.lred }
    local function okState(s)
        if type(s) ~= "table" or type(s.b) ~= "table" or (s.turn ~= 1 and s.turn ~= 2) or type(s.ply) ~= "number" then return false end
        for r = 1, N do
            if type(s.b[r]) ~= "table" then return false end
            for c = 1, N do local v = s.b[r][c] if v ~= 0 and v ~= 1 and v ~= 2 and v ~= BLOCK then return false end end
        end
        return true
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("microbes")
        for _, k in ipairs{ "mode", "level" } do local v = st:readSetting(k) if v ~= nil and v ~= 1 and v ~= 2 and v ~= 3 then st:delSetting(k) end end
        for _, k in ipairs{ "score_cpu", "score_2p" } do
            local sc = st:readSetting(k)
            if sc ~= nil then
                if type(sc) ~= "table" then sc = {} end
                for i = 1, 3 do if type(sc[i]) ~= "number" or sc[i] < 0 then sc[i] = 0 end end
                st:saveSetting(k, sc)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(okState, type(sv) == "table" and sv.S)
            if not (ok and good) then st:delSetting("game") end
        end
        pcall(st.flush, st)
    end
    D.run{
        app = "microbes", title = "Microbes", color = K.rgb(0x2A, 0x7A, 0x5A), on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 3,
        options = { { key = "board", label = "Board", choices = { "Open", "Cross in the middle", "Four pillars", "Walls" }, values = { "none", "cross", "pillars", "walls" }, default = 1 } },
        order = function(s, m) return m.gain * 2 + (m.jump and 0 or 1) end,
        rules = "Each side starts with two cells in opposite corners. Blue moves first.\n\nOn your turn move one of your cells to an empty square:\n• Next to it (any of the 8 squares around): it grows, the old cell stays, so you gain a cell.\n• Two squares away (the ring just beyond): it jumps, leaving its old square empty.\n\nWherever it lands, every enemy cell touching that square (in any of 8 directions) turns into yours.\n\nThe game ends when the board is full or a side has no cells left. If the player to move can't move at all, the other side takes all the empty squares and the game ends. Most cells wins.\n\nTap one of your cells, then a highlighted square: green = grow, yellow = jump. Tapping an empty square next to your cells grows straight into it. Setup… picks a board with walls.",
        new = function(opt)
            local b = D.grid(N, N, 0)
            b[1][1], b[N][N], b[1][N], b[N][1] = 1, 1, 2, 2
            for _, q in ipairs(LAYOUTS[opt.board] or {}) do b[q[1]][q[2]] = BLOCK end
            return { b = b, turn = 1, ply = 0 }
        end,
        moves = moves,
        play = play,
        over = over,
        eval = function(s) local n = count(s.b) return (n[1] - n[2]) * 10 end,
        status = function(s) local n = count(s.b) return string.format("Blue %d · Red %d", n[1], n[2]) end,
        result_text = function(s, r, ctx)
            local f = finalCount(s)
            local who = r == 0 and "Draw" or (ctx.mode() == 3 and (r == 1 and "Blue wins" or "Red wins") or (ctx.human(r) and "You win! ★" or "The computer wins"))
            return string.format("%s · Blue %d – Red %d", who, f[1], f[2])
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0xE6, 0xEF, 0xE8))
            local dest = {}
            if ui.sel then
                for _, m in ipairs(movesFor(s.b, s.turn, true)) do
                    if m[1] == ui.sel[1] and m[2] == ui.sel[2] then dest[m[3] * 16 + m[4]] = m.jump and 2 or 1 end
                end
            end
            local last = ui.last
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                local v = s.b[r][c]
                if v == BLOCK then
                    K.rbox(bb, cx + 3, cy + 3, cell - 6, cell - 6, K.rgb(0x40, 0x40, 0x48), false, 0, 8)
                else
                    K.rbox(bb, cx + 3, cy + 3, cell - 6, cell - 6, K.WHITE, K.rgb(0xA8, 0xB8, 0xAC), 2, 8)
                    if v == 1 or v == 2 then
                        local mid, rad = math.floor(cell / 2), math.floor(cell * 0.38)
                        K.circle(bb, cx + mid, cy + mid, rad, COL[v])
                        K.circle(bb, cx + mid - math.floor(rad * 0.3), cy + mid - math.floor(rad * 0.3), math.floor(rad * 0.25), LIGHT[v])
                        if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, cx + mid, cy + mid, rad + 6, K.C.yellow, 6) end
                    end
                    if last and not last.pass and last[3] == r and last[4] == c then K.rbox(bb, cx + 6, cy + 6, cell - 12, cell - 12, false, K.C.purple, 4, 8) end
                    local d = dest[r * 16 + c]
                    if d then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.16), d == 1 and K.C.green or K.C.orange) end
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
            if not onBoard(r, c) then return end
            local v = s.b[r][c]
            if v == s.turn then if ui.sel and ui.sel[1] == r and ui.sel[2] == c then ui.sel = nil else ui.sel = { r, c } end return true end
            if v == 0 then
                local ms = movesFor(s.b, s.turn)
                if ui.sel then
                    for _, m in ipairs(ms) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c then ui.sel = nil return m end end
                end
                -- no selection (or not reachable from it): grow into it from any cell next to it
                for _, m in ipairs(ms) do if not m.jump and m[3] == r and m[4] == c then ui.sel = nil return m end end
            end
            ui.sel = nil
            return true
        end,
    }
end
