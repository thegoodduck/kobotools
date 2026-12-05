-- Go 9x9: The ancient board game on a 9x9 board, vs computer or a friend
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.go9 = function(on_close)
    local K = require("ktkit")
    K.seed()
    local N = 9
    local b, turn, ko, passes, caps, vsCpu, hist, G
    local st = K.settings("go9")
    vsCpu = st:readSetting("cpu", true)
    local function setup()
        b = {} for r = 1, N do b[r] = {} for c = 1, N do b[r][c] = 0 end end
        turn, ko, passes, caps, hist = 1, nil, 0, { 0, 0 }, {}
    end
    local function nbrs(r, c)
        local t = {}
        if r > 1 then t[#t + 1] = { r - 1, c } end
        if r < N then t[#t + 1] = { r + 1, c } end
        if c > 1 then t[#t + 1] = { r, c - 1 } end
        if c < N then t[#t + 1] = { r, c + 1 } end
        return t
    end
    local function group(r, c)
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
    local function play(r, c, test)
        if b[r][c] ~= 0 or (ko and ko[1] == r and ko[2] == c) then return false end
        local save = K.copy(b)
        b[r][c] = turn
        local captured = {}
        for _, q in ipairs(nbrs(r, c)) do
            if b[q[1]][q[2]] == 3 - turn then
                local stones, nl = group(q[1], q[2])
                if nl == 0 then for _, s in ipairs(stones) do b[s[1]][s[2]] = 0; captured[#captured + 1] = s end end
            end
        end
        local _, mylibs = group(r, c)
        if mylibs == 0 then b = save; return false end
        if test then local n = #captured; b = save; return true, n end
        hist[#hist + 1] = { board = save, turn = turn, ko = ko, caps = { caps[1], caps[2] } }
        caps[turn] = caps[turn] + #captured
        ko = (#captured == 1) and captured[1] or nil
        turn = 3 - turn
        passes = 0
        return true
    end
    local function score()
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
    local function status()
        local s1, s2 = score()
        G.set(string.format("%s to play   captures ⚫%d ⚪%d   area ⚫%d ⚪%.1f", turn == 1 and "Black" or "White", caps[1], caps[2], s1, s2))
        -- every status update saves the game (with the last few undo steps), so it survives closing the app
        local h = {}
        for i = math.max(1, #hist - 9), #hist do h[#h + 1] = hist[i] end
        st:saveSetting("game", { b = b, turn = turn, ko = ko, passes = passes, caps = caps, hist = h }); st:flush()
    end
    local function restore()
        local g = st:readSetting("game")
        if type(g) ~= "table" or type(g.b) ~= "table" or #g.b ~= N then return false end
        b, turn, ko, passes, caps, hist = g.b, g.turn == 2 and 2 or 1, g.ko, g.passes or 0, g.caps or { 0, 0 }, g.hist or {}
        return true
    end
    local function cpuMove()
        local best, bs = nil, -1e9
        for r = 1, N do for c = 1, N do
            local ok, n = play(r, c, true)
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
        if best and bs > -20 then play(best[1], best[2]) else passes = passes + 1; turn = 3 - turn end
    end
    local function paint(bb, x, y, w, h)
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
        if vsCpu and turn == 2 then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if play(r, c) then
            status(); G.redraw()
            if vsCpu then require("ui/uimanager"):scheduleIn(0.6, function() cpuMove(); status(); G.redraw() end) end
        else G.set("Illegal move (occupied, suicide or ko)") end
    end
    if not restore() then setup() end
    G = K.game{ title = "Go 9×9", color = K.C.brown, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Pass", callback = function()
            passes = passes + 1; turn = 3 - turn
            if passes >= 2 then local s1, s2 = score(); K.info(string.format("Game over\nBlack %d — White %.1f (incl. 5.5 komi)\n%s wins", s1, s2, s1 > s2 and "Black" or "White")) end
            if vsCpu and turn == 2 then cpuMove() end
            status(); G.redraw() end },
          { text = "Undo", callback = function()
            local n = vsCpu and 2 or 1
            for _ = 1, n do local hh = table.remove(hist); if hh then b, turn, ko, caps = hh.board, hh.turn, hh.ko, hh.caps end end
            status(); G.redraw() end },
          { text = "New", callback = function() setup(); status(); G.redraw(true) end },
          { text = vsCpu and "vs CPU" or "2 players", callback = function()
            vsCpu = not vsCpu; st:saveSetting("cpu", vsCpu); st:flush()
            G.buttons[1][4]:setText(vsCpu and "vs CPU" or "2 players", G.buttons[1][4].width); setup(); status(); G.redraw(true) end } } } }
    status(); G.show()
    if vsCpu and turn == 2 then require("ui/uimanager"):scheduleIn(0.6, function() cpuMove(); status(); G.redraw() end) end
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_go9", is_doc_only = false }
