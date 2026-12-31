-- Takuzu: Binary logic puzzle: fill red and blue, no three in a row, balanced lines
-- ENGINE START
local function valid(a, n)
    -- partial validity check for grid a (0 empty, 1, 2)
    for i = 1, n do
        local cr, cc = { 0, 0 }, { 0, 0 }
        for j = 1, n do
            if a[i][j] > 0 then cr[a[i][j]] = cr[a[i][j]] + 1 end
            if a[j][i] > 0 then cc[a[j][i]] = cc[a[j][i]] + 1 end
            if j >= 3 then
                if a[i][j] > 0 and a[i][j] == a[i][j - 1] and a[i][j] == a[i][j - 2] then return false end
                if a[j][i] > 0 and a[j][i] == a[j - 1][i] and a[j][i] == a[j - 2][i] then return false end
            end
        end
        if cr[1] > n / 2 or cr[2] > n / 2 or cc[1] > n / 2 or cc[2] > n / 2 then return false end
    end
    return true
end
local function validAt(a, n, r, c)
    local cr, cc = { 0, 0 }, { 0, 0 }
    for j = 1, n do
        local v = a[r][j]; if v > 0 then cr[v] = cr[v] + 1 end
        v = a[j][c]; if v > 0 then cc[v] = cc[v] + 1 end
        if j >= 3 then
            if a[r][j] > 0 and a[r][j] == a[r][j - 1] and a[r][j] == a[r][j - 2] then return false end
            if a[j][c] > 0 and a[j][c] == a[j - 1][c] and a[j][c] == a[j - 2][c] then return false end
        end
    end
    return cr[1] <= n / 2 and cr[2] <= n / 2 and cc[1] <= n / 2 and cc[2] <= n / 2
end
local function solve(a, n, limit)
    local count = 0
    local function rec(k)
        if k > n * n then count = count + 1; return count >= limit end
        local r, c = math.floor((k - 1) / n) + 1, (k - 1) % n + 1
        if a[r][c] > 0 then return rec(k + 1) end
        local order = math.random(2) == 1 and { 1, 2 } or { 2, 1 }
        for _, v in ipairs(order) do
            a[r][c] = v
            if validAt(a, n, r, c) and rec(k + 1) then return true end
        end
        a[r][c] = 0
        return false
    end
    rec(1)
    return count
end
local function tkCopy(a) local t = {} for r, row in ipairs(a) do t[r] = {} for c, v in ipairs(row) do t[r][c] = v end end return t end
-- no two rows alike and no two columns alike (the usual third Takuzu rule; the app does not ask for it, but its
-- answers keep it so a player who knows the rule is never led astray)
local function tkDistinct(a, n)
    local rows, cols = {}, {}
    for i = 1, n do
        local r, c = {}, {}
        for j = 1, n do r[j] = a[i][j]; c[j] = a[j][i] end
        local rk, ck = table.concat(r), table.concat(c)
        if rows[rk] or cols[ck] then return false end
        rows[rk], cols[ck] = true, true
    end
    return true
end
-- a full answer, then clues taken away while the answer stays the only one (a try budget for 10x10)
local function tkMake(N)
    local sol
    repeat
        sol = {} for r = 1, N do sol[r] = {} for c = 1, N do sol[r][c] = 0 end end
        solve(sol, N, 1)
    until tkDistinct(sol, N)
    local givens = tkCopy(sol)
    local cells = {} for i = 1, N * N do cells[i] = i end
    for i = #cells, 2, -1 do local j = math.random(i); cells[i], cells[j] = cells[j], cells[i] end
    local budget = N == 10 and 60 or 200
    for _, k in ipairs(cells) do
        if budget <= 0 then break end
        local r, c = math.floor((k - 1) / N) + 1, (k - 1) % N + 1
        local keep = givens[r][c]
        givens[r][c] = 0
        local test = tkCopy(givens)
        budget = budget - 1
        if solve(test, N, 2) ~= 1 then givens[r][c] = keep end
    end
    return sol, givens
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("takuzu")
    local sizes = { 6, 8, 10 }
    local si = st:readSetting("size", 1)
    if not sizes[si] then si = 1 end -- a damaged setting must not stop the app from opening
    local N, sol, givens, g, G
    local function setup()
        N = sizes[si]
        sol, givens = tkMake(N)
        g = K.copy(givens)
    end
    local function full() for r = 1, N do for c = 1, N do if g[r][c] == 0 then return false end end end return true end
    local function status()
        if full() and valid(g, N) then
            G.set("Solved! Tap New for another")
        else
            local e = 0 for r = 1, N do for c = 1, N do if g[r][c] == 0 then e = e + 1 end end end
            G.set(N .. "×" .. N .. "   " .. e .. " empty" .. (valid(g, N) and "" or "   ⚠ rule broken"))
        end
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local cx, cy = gr.xy(r, c)
            cx, cy = x + cx, y + cy
            K.box(bb, cx, cy, gr.cell, gr.cell, K.WHITE, K.GRAY, 2)
            local v = g[r][c]
            if v > 0 then
                local col = v == 1 and K.C.red or K.C.blue
                if givens[r][c] > 0 then K.fill(bb, cx + 4, cy + 4, gr.cell - 8, gr.cell - 8, col); K.drawText(bb, "•", 40, cx, cy, gr.cell, gr.cell, K.WHITE, true)
                else K.circle(bb, cx + math.floor(gr.cell / 2), cy + math.floor(gr.cell / 2), math.floor(gr.cell * 0.42), col) end
                K.drawText(bb, v == 1 and "0" or "1", math.floor(gr.cell * 0.4), cx, cy, gr.cell, gr.cell, K.WHITE, true)
            end
        end end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r or givens[r][c] > 0 then return end
        g[r][c] = (g[r][c] + 1) % 3
        status(); G.redraw(full() and valid(g, N))
    end
    local function newGame() K.busy("Generating puzzle…", function() setup() end, function() status(); G.redraw(true) end) end
    setup()
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "takuzu",
        get = function() if full() and valid(g, N) then return nil end return { N = N, sol = sol, givens = givens, g = g } end,
        set = function(t) if t.N ~= N or type(t.g) ~= "table" or #t.g ~= N then return false end sol, givens, g = t.sol, t.givens, t.g end },
        title = "Takuzu", color = K.C.blue, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New", callback = newGame },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Size " .. N, callback = function() si = si % #sizes + 1; st:saveSetting("size", si); st:flush(); G.buttons[1][2]:setText("Size " .. sizes[si], G.buttons[1][2].width); newGame() end },
          { text = "Check", callback = function()
            local wrong = 0 for r = 1, N do for c = 1, N do if g[r][c] > 0 and g[r][c] ~= sol[r][c] then wrong = wrong + 1 end end end
            K.info(wrong == 0 and "No mistakes so far." or (wrong .. " cell(s) differ from the solution."), 3) end },
          { text = "Rules", callback = function() K.viewer("Takuzu", "Fill every cell red (0) or blue (1).\n• No more than two of the same colour next to each other in a row or column.\n• Each row and column has as many reds as blues.\nTap a cell to cycle empty → red → blue. Squares are given clues.") end } } } }
    status(); G.show()
end
