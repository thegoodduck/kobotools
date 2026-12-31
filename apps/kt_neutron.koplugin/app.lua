-- Neutron: share one neutral piece with your rival. Slide it home to win — then slide one of your own pieces to block theirs.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 5
    local ALL = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local function slideEnds(b, r, c)
        local out = {}
        for _, d in ipairs(ALL) do
            local rr, cc = r, c
            while rr + d[1] >= 1 and rr + d[1] <= N and cc + d[2] >= 1 and cc + d[2] <= N and not b[rr + d[1]][cc + d[2]] do rr, cc = rr + d[1], cc + d[2] end
            if rr ~= r or cc ~= c then out[#out + 1] = { rr, cc } end
        end
        return out
    end
    local function home(p) return p == 1 and N or 1 end
    local function findN(b) for r = 1, N do for c = 1, N do if b[r][c] == 3 then return r, c end end end end
    local function pieceMoves(b, p, out, pre)
        for r = 1, N do for c = 1, N do if b[r][c] == p then
            for _, e in ipairs(slideEnds(b, r, c)) do
                local m = { r, c, e[1], e[2] }
                if pre then m.n = pre end
                out[#out + 1] = m
            end
        end end end
        return out
    end
    local function moves(s)
        local b, p = s.b, s.turn
        if s.first then return pieceMoves(b, p, {}) end
        local out = {}
        local nr, nc = findN(b)
        for _, e in ipairs(slideEnds(b, nr, nc)) do
            if e[1] == 1 or e[1] == N then out[#out + 1] = { n = { e[1], e[2] } } else
                b[nr][nc] = nil; b[e[1]][e[2]] = 3
                local k = #out
                pieceMoves(b, p, out, { e[1], e[2] })
                if #out == k then out[#out + 1] = { n = { e[1], e[2] } } end
                b[e[1]][e[2]] = nil; b[nr][nc] = 3
            end
        end
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        if m.n then local nr, nc = findN(b) b[nr][nc] = nil; b[m.n[1]][m.n[2]] = 3 end
        if m[1] then b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = nil end
        return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
    end
    local function over(s)
        local nr = findN(s.b)
        if nr == N then return 1 elseif nr == 1 then return 2 end
        if s.ply >= 200 then return 0 end
    end
    local function eval(s)
        -- how many ways the side to move could slide the neutron home right now
        local nr, nc = findN(s.b)
        local e = 0
        for _, t in ipairs(slideEnds(s.b, nr, nc)) do
            if t[1] == N then e = e + 3 elseif t[1] == 1 then e = e - 3 end
        end
        return e + (nr - 3) * 0.5
    end
    local function geom(w, h)
        local cs = math.floor(math.min(w, h) / N)
        return cs, math.floor((w - cs * N) / 2), math.floor((h - cs * N) / 2)
    end
    local COL = { K.C.blue, K.C.red }
    local function okState(s)
        if type(s) ~= "table" or type(s.b) ~= "table" or (s.turn ~= 1 and s.turn ~= 2) or type(s.ply) ~= "number" then return false end
        local neutrons = 0
        for r = 1, N do
            if type(s.b[r]) ~= "table" then return false end
            for c = 1, N do
                local v = s.b[r][c]
                if v == 3 then neutrons = neutrons + 1 elseif v ~= nil and v ~= 1 and v ~= 2 then return false end
            end
        end
        return neutrons == 1
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("neutron")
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
        app = "neutron", title = "Neutron", color = K.C.cyan, on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 6,
        rules = "Both players share the yellow neutron. Your home row is the row your own pieces start on (Blue: bottom, Red: top). Get the neutron onto YOUR home row to win — or leave your opponent unable to move it.\n\nEach turn: first slide the neutron, then slide one of your own pieces. Everything slides like a queen in chess but ALWAYS as far as it can go — until it hits the edge or another piece.\n\nCareful: if you slide the neutron onto your opponent's home row, they win. On the very first move of the game Blue only moves a piece.\n\nTap the neutron, then where it slides to; then tap one of your pieces and its target.",
        new = function()
            local b = D.grid(N, N, nil)
            for c = 1, N do b[1][c] = 2; b[N][c] = 1 end
            b[3][3] = 3
            return { b = b, turn = 1, first = true, ply = 0 }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s, ctx) return s.first and "move one of your pieces" or "neutron first, then a piece" end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cs, ox, oy = geom(w, h)
            local hint = {}
            if ctx.human(s.turn) and not ctx.thinking() then
                local b = s.b
                if ui.n then b = D.copy(s.b) local nr, nc = findN(b) b[nr][nc] = nil; b[ui.n[1]][ui.n[2]] = 3 end
                if not s.first and not ui.n then
                    if ui.selN then local nr, nc = findN(b) for _, e in ipairs(slideEnds(b, nr, nc)) do hint[e[1] * 16 + e[2]] = K.C.yellow end end
                elseif ui.sel then
                    for _, e in ipairs(slideEnds(b, ui.sel[1], ui.sel[2])) do hint[e[1] * 16 + e[2]] = K.C.green end
                end
            end
            for r = 1, N do for c = 1, N do
                local ax, ay = x + ox + (c - 1) * cs, y + oy + (r - 1) * cs
                K.fill(bb, ax, ay, cs, cs, r == 1 and K.C.lred or (r == N and K.C.lblue or K.C.lyellow))
                K.border(bb, ax, ay, cs, cs, 2, K.GRAY)
                local p = s.b[r][c]
                if ui.n then
                    local nr, nc = findN(s.b)
                    if r == nr and c == nc then p = nil end
                    if r == ui.n[1] and c == ui.n[2] then p = 3 end
                end
                local cx, cy = ax + cs / 2, ay + cs / 2
                if p == 3 then
                    D.stone(K, bb, cx, cy, cs * 0.36, K.C.yellow)
                    K.drawText(bb, "N", math.floor(cs * 0.3), ax, ay, cs, cs, K.BLACK, true)
                elseif p then D.stone(K, bb, cx, cy, cs * 0.36, COL[p]) end
                if hint[r * 16 + c] then D.stone(K, bb, cx, cy, cs * 0.14, hint[r * 16 + c]) end
                if (ui.sel and ui.sel[1] == r and ui.sel[2] == c) or (ui.selN and p == 3 and not ui.n) then K.border(bb, ax + 3, ay + 3, cs - 6, cs - 6, 6, K.C.yellow) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h)
            local c, r = math.floor((tx - ox) / cs) + 1, math.floor((ty - oy) / cs) + 1
            if r < 1 or r > N or c < 1 or c > N then return end
            local ms = moves(s)
            if not s.first and not ui.n then
                local nr, nc = findN(s.b)
                if r == nr and c == nc then ui.selN = true return true end
                if ui.selN then
                    for _, m in ipairs(ms) do
                        if m.n[1] == r and m.n[2] == c then
                            if not m[1] then return m end
                            ui.n, ui.selN = { r, c }, nil
                            return true
                        end
                    end
                end
                ui.selN = nil
                return true
            end
            local b = s.b
            if ui.n then b = D.copy(s.b) local nr, nc = findN(b) b[nr][nc] = nil; b[ui.n[1]][ui.n[2]] = 3 end
            if b[r][c] == s.turn then ui.sel = { r, c } return true end
            if ui.sel then
                for _, m in ipairs(ms) do
                    if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c and
                        ((s.first and not m.n) or (m.n and ui.n and m.n[1] == ui.n[1] and m.n[2] == ui.n[2])) then return m end
                end
            end
            ui.sel = nil
            if ui.n then
                local nr, nc = findN(s.b)
                if r == ui.n[1] and c == ui.n[2] then ui.n = nil end -- tap the moved neutron to take it back
            end
            return true
        end,
    }
end
