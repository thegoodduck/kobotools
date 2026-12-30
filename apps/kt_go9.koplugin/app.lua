-- Go 9x9: The ancient board game on a 9x9 board, vs computer or a friend

-- ENGINE START
-- rules on a state table s = { b = 9x9 board (0 empty, 1 black, 2 white), turn, ko, passes, caps, hist }
local N = 9
local function newGame()
    local b = {} for r = 1, N do b[r] = {} for c = 1, N do b[r][c] = 0 end end
    return { b = b, turn = 1, ko = nil, passes = 0, caps = { 0, 0 }, hist = {} }
end
local function copyBoard(b)
    local t = {} for r = 1, N do t[r] = {} for c = 1, N do t[r][c] = b[r][c] end end
    return t
end
local function nbrs(r, c)
    local t = {}
    if r > 1 then t[#t + 1] = { r - 1, c } end
    if r < N then t[#t + 1] = { r + 1, c } end
    if c > 1 then t[#t + 1] = { r, c - 1 } end
    if c < N then t[#t + 1] = { r, c + 1 } end
    return t
end
-- the stones of the group at (r, c) and its number of liberties
local function group(b, r, c)
    local col = b[r][c]
    local seen, stones, libs = {}, {}, {}
    local stack = { { r, c } }
    seen[r * 10 + c] = true
    while #stack > 0 do
        local p = table.remove(stack)
        stones[#stones + 1] = p
        for _, q in ipairs(nbrs(p[1], p[2])) do
            local v = b[q[1]][q[2]]
            if v == 0 then libs[q[1] * 10 + q[2]] = true
            elseif v == col and not seen[q[1] * 10 + q[2]] then seen[q[1] * 10 + q[2]] = true; stack[#stack + 1] = q end
        end
    end
    local nl = 0 for _ in pairs(libs) do nl = nl + 1 end
    return stones, nl
end
-- play for s.turn at (r, c); with test set only check it. Returns ok, stones captured.
local function play(s, r, c, test)
    local b = s.b
    if b[r][c] ~= 0 or (s.ko and s.ko[1] == r and s.ko[2] == c) then return false end
    local save = copyBoard(b)
    local turn = s.turn
    b[r][c] = turn
    local captured = {}
    for _, q in ipairs(nbrs(r, c)) do
        if b[q[1]][q[2]] == 3 - turn then
            local stones, nl = group(b, q[1], q[2])
            if nl == 0 then for _, p in ipairs(stones) do b[p[1]][p[2]] = 0; captured[#captured + 1] = p end end
        end
    end
    local mine, mylibs = group(b, r, c)
    if mylibs == 0 then s.b = save; return false end
    if test then local n = #captured; s.b = save; return true, n end
    s.hist[#s.hist + 1] = { board = save, turn = turn, ko = s.ko, caps = { s.caps[1], s.caps[2] }, passes = s.passes }
    s.caps[turn] = s.caps[turn] + #captured
    -- a ko: one stone taken by a lone stone that is left with that one liberty
    s.ko = (#captured == 1 and #mine == 1 and mylibs == 1) and captured[1] or nil
    s.turn = 3 - turn
    s.passes = 0
    return true
end
-- a pass also lifts any ko ban
local function pass(s)
    s.hist[#s.hist + 1] = { board = copyBoard(s.b), turn = s.turn, ko = s.ko, caps = { s.caps[1], s.caps[2] }, passes = s.passes }
    s.passes = s.passes + 1
    s.turn = 3 - s.turn
    s.ko = nil
end
-- area scoring: stones plus empty regions bordered by one colour; White gets 5.5 komi
local function score(b)
    local area = { 0, 0 }
    local seen = {}
    for r = 1, N do for c = 1, N do
        if b[r][c] > 0 then area[b[r][c]] = area[b[r][c]] + 1
        elseif not seen[r * 10 + c] then
            local stack, region, border = { { r, c } }, 0, {}
            seen[r * 10 + c] = true
            while #stack > 0 do
                local p = table.remove(stack)
                region = region + 1
                for _, q in ipairs(nbrs(p[1], p[2])) do
                    local v = b[q[1]][q[2]]
                    if v == 0 and not seen[q[1] * 10 + q[2]] then seen[q[1] * 10 + q[2]] = true; stack[#stack + 1] = q
                    elseif v > 0 then border[v] = true end
                end
            end
            if border[1] and not border[2] then area[1] = area[1] + region elseif border[2] and not border[1] then area[2] = area[2] + region end
        end
    end end
    return area[1], area[2] + 5.5
end
-- the computer's move for s.turn: a point { r, c }, or nil to pass
local function cpuPick(s)
    local turn = s.turn
    local best, bs = nil, -1e9
    for r = 1, N do for c = 1, N do
        local ok, n = play(s, r, c, true)
        local b = s.b
        if ok then
            -- avoid filling own eyes
            local own = 0 for _, q in ipairs(nbrs(r, c)) do if b[q[1]][q[2]] == turn then own = own + 1 end end
            local eye = own == #nbrs(r, c)
            local sc = n * 10 + math.random() * 3 - (eye and 50 or 0)
            -- prefer near the centre early and next to opponents
            sc = sc - (math.abs(r - 5) + math.abs(c - 5)) * 0.2
            for _, q in ipairs(nbrs(r, c)) do if b[q[1]][q[2]] == 3 - turn then sc = sc + 1.5 end end
            if sc > bs then best, bs = { r, c }, sc end
        end
    end end
    if best and bs > -20 then return best end
    return nil
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.seed()
    local S, vsCpu, G
    local st = K.settings("go9")
    vsCpu = st:readSetting("cpu", true)
    local function setup() S = newGame() end
    local function status()
        local s1, s2 = score(S.b)
        G.set(string.format("%s to play   captures ⚫%d ⚪%d   area ⚫%d ⚪%.1f", S.turn == 1 and "Black" or "White", S.caps[1], S.caps[2], s1, s2))
        -- every status update saves the game (with the last few undo steps), so it survives closing the app
        local h = {}
        for i = math.max(1, #S.hist - 9), #S.hist do h[#h + 1] = S.hist[i] end
        st:saveSetting("game", { b = S.b, turn = S.turn, ko = S.ko, passes = S.passes, caps = S.caps, hist = h }); st:flush()
    end
    local function restore()
        local g = st:readSetting("game")
        if type(g) ~= "table" or type(g.b) ~= "table" or #g.b ~= N then return false end
        S = { b = g.b, turn = g.turn == 2 and 2 or 1, ko = g.ko, passes = g.passes or 0, caps = g.caps or { 0, 0 }, hist = g.hist or {} }
        return true
    end
    local function gameOver()
        local s1, s2 = score(S.b)
        K.info(string.format("Game over\nBlack %d — White %.1f (incl. 5.5 komi)\n%s wins", s1, s2, s1 > s2 and "Black" or "White"))
    end
    local function cpuMove()
        local m = cpuPick(S)
        if m then play(S, m[1], m[2]) else pass(S) end
    end
    local function paint(bb, x, y, w, h)
        local b = S.b
        local gr = K.grid(w, h, N, N)
        K.fill(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, K.C.wood)
        local half = math.floor(gr.cell / 2)
        for i = 1, N do
            local ax, ay = gr.xy(i, 1)
            K.fill(bb, x + ax + half, y + ay + half - 1, gr.cell * (N - 1), 3, K.BLACK)
            ax, ay = gr.xy(1, i)
            K.fill(bb, x + ax + half - 1, y + ay + half, 3, gr.cell * (N - 1), K.BLACK)
        end
        for _, p in ipairs({ { 3, 3 }, { 3, 7 }, { 7, 3 }, { 7, 7 }, { 5, 5 } }) do local ax, ay = gr.xy(p[1], p[2]); K.circle(bb, x + ax + half, y + ay + half, 8, K.BLACK) end
        for r = 1, N do for c = 1, N do
            if b[r][c] > 0 then
                local ax, ay = gr.xy(r, c)
                K.disc(bb, x + ax + half, y + ay + half, half - 4, b[r][c] == 1 and K.BLACK or K.WHITE, K.BLACK, 3)
            end
        end end
    end
    local function tap(tx, ty)
        if vsCpu and S.turn == 2 then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if play(S, r, c) then
            status(); G.redraw()
            if vsCpu then require("ui/uimanager"):scheduleIn(0.6, function() cpuMove(); status(); G.redraw() end) end
        else G.set("Illegal move (occupied, suicide or ko)") end
    end
    if not restore() then setup() end
    G = K.game{ title = "Go 9×9", color = K.C.brown, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Pass", callback = function()
            pass(S)
            -- vs the computer it answers at once; if it passes too, both have passed
            if S.passes < 2 and vsCpu and S.turn == 2 then cpuMove() end
            if S.passes >= 2 then gameOver() end
            status(); G.redraw() end },
          { text = "Undo", callback = function()
            local n = vsCpu and 2 or 1
            for _ = 1, n do local hh = table.remove(S.hist); if hh then S.b, S.turn, S.ko, S.caps, S.passes = hh.board, hh.turn, hh.ko, hh.caps, hh.passes or 0 end end
            status(); G.redraw() end },
          { text = "New", callback = function() setup(); status(); G.redraw(true) end },
          { text = vsCpu and "vs CPU" or "2 players", callback = function()
            vsCpu = not vsCpu; st:saveSetting("cpu", vsCpu); st:flush()
            G.buttons[1][4]:setText(vsCpu and "vs CPU" or "2 players", G.buttons[1][4].width); setup(); status(); G.redraw(true) end } } } }
    status(); G.show()
    if vsCpu and S.turn == 2 then require("ui/uimanager"):scheduleIn(0.6, function() cpuMove(); status(); G.redraw() end) end
end
