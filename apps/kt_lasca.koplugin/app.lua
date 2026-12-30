-- Lasca: Emanuel Lasker's column checkers. Captured men go under the capturing column; free them back
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    local N = R.N
    local cache = setmetatable({}, { __mode = "k" })
    local function moves(s)
        local ms = cache[s]
        if not ms then ms = R.moves(s); cache[s] = ms end
        return ms
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 30, h - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local FACE = { w = K.rgb(0xF6, 0xF2, 0xE8), W = K.rgb(0xF6, 0xF2, 0xE8), r = K.rgb(0xC8, 0x30, 0x30), R = K.rgb(0xC8, 0x30, 0x30) }
    local INK = { w = K.BLACK, W = K.BLACK, r = K.WHITE, R = K.WHITE }
    -- moves that start at the picked column and follow the squares tapped so far
    local function matching(s, ui)
        local out = {}
        if not ui.sel then return out end
        for _, m in ipairs(moves(s)) do
            local ok = m.path[1][1] == ui.sel[1] and m.path[1][2] == ui.sel[2]
            for i, q in ipairs(ui.via or {}) do
                local p = m.path[i + 1]
                if not p or p[1] ~= q[1] or p[2] ~= q[2] then ok = false break end
            end
            if ok then out[#out + 1] = m end
        end
        return out
    end
    local function okState(s)
        if type(s) ~= "table" or type(s.b) ~= "table" or (s.turn ~= 1 and s.turn ~= 2) or type(s.ply) ~= "number" then return false end
        for r = 1, N do
            if type(s.b[r]) ~= "table" then return false end
            for c = 1, N do local col = s.b[r][c] if type(col) ~= "string" or col:find("[^wWrR]") then return false end end
        end
        return true
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("lasca")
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
        app = "lasca", title = "Lasca", color = K.rgb(0x6A, 0x2A, 0x2A), on_close = on_close,
        names = { "White", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 8,
        order = function(s, m) return m.n * 10 end,
        rules = "Lasca is checkers on a 7×7 board, invented by the chess champion Emanuel Lasker in 1911. Each side has eleven men on the light squares. White moves first.\n\nMoving: a man (soldier) steps one square diagonally forward. When it reaches the far row it becomes an officer (★), which moves diagonally forwards or backwards.\n\nTaking: jump over an enemy column diagonally onto the empty square behind it. You take only the TOP man of that column and put him at the bottom of your own column. Whatever was underneath stays where it was, and may now be on your side again. Keep jumping while you can; you can't jump the same column twice in one turn. Taking is compulsory, but you choose which take. Becoming an officer ends the move.\n\nA column belongs to whoever's man is on top, and moves as that man. The small bars under a piece show what is under it, top to bottom.\n\nYou lose when you can't move: every column you own is taken over or blocked.\n\nTap a column, then where it goes; for a choice of routes, tap each landing square in turn.",
        new = function() return R.new() end,
        moves = moves, play = R.play, over = R.over, eval = R.eval,
        status = function(s)
            local n = R.count(s)
            local caps = moves(s)[1]
            return string.format("White %d columns · Red %d%s", n[1], n[2], (caps and caps.n > 0) and " · you must take" or "")
        end,
        result_text = function(s, r, ctx)
            if r == 0 then return "Draw · 300 moves played" end
            if ctx.mode() == 3 then return (r == 1 and "White" or "Red") .. " wins: the other side can't move" end
            return ctx.human(r) and "You win! ★  Your opponent can't move" or "The computer wins: you can't move"
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xE0, 0xD0))
            local dest, mids = {}, {}
            for _, m in ipairs(matching(s, ui)) do
                local q = m.path[#(ui.via or {}) + 2] or m.path[#m.path]
                dest[q[1] * 16 + q[2]] = true
            end
            local last = ui.last
            local lastSq = {}
            if last and last.path then for _, q in ipairs(last.path) do lastSq[q[1] * 16 + q[2]] = true end end
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                local play = (r + c) % 2 == 0
                K.fill(bb, cx, cy, cell, cell, play and K.rgb(0xD8, 0xC8, 0xA8) or K.rgb(0x5A, 0x6A, 0x58))
                if play and lastSq[r * 16 + c] then K.rbox(bb, cx + 4, cy + 4, cell - 8, cell - 8, false, K.C.purple, 4, 6) end
                local col = s.b[r][c]
                if col ~= "" then
                    local n = #col
                    local shown = math.min(n - 1, 4)
                    local bar = math.max(12, math.floor(cell * 0.11))
                    local rad = math.floor(cell * 0.32) - shown * 6
                    local mx = cx + math.floor(cell / 2)
                    local my = cy + math.floor(cell / 2) - math.floor(shown * bar / 2)
                    -- the men underneath, as bars below the top piece (top to bottom)
                    for k = shown, 1, -1 do
                        local q = col:sub(k + 1, k + 1)
                        local by = my + rad - 2 + (k - 1) * bar
                        K.rbox(bb, mx - rad + 4, by - 2, 2 * rad - 8, bar + 2, FACE[q], K.BLACK, 2, 4)
                    end
                    local t = col:sub(1, 1)
                    K.circle(bb, mx, my, rad, K.BLACK)
                    K.circle(bb, mx, my, rad - 3, FACE[t])
                    if t == "W" or t == "R" then K.drawText(bb, "★", math.floor(rad * 0.9), mx - rad, my - rad, 2 * rad, 2 * rad, t == "W" and K.C.orange or K.C.yellow, true) end
                    if n > 5 then K.drawText(bb, tostring(n), math.floor(cell * 0.16), cx + cell - math.floor(cell * 0.3), cy + 2, math.floor(cell * 0.3), math.floor(cell * 0.22), K.BLACK, true) end
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, mx, my, rad + 8, K.C.yellow, 6) end
                end
                if dest[r * 16 + c] then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.13), K.C.green) end
                for _, q in ipairs(ui.via or {}) do
                    if q[1] == r and q[2] == c then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.13), K.C.orange) end
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
            if r < 1 or r > N or c < 1 or c > N then return end
            local col = s.b[r][c]
            if col ~= "" and R.OWN[col:sub(1, 1)] == s.turn and not (ui.via and #ui.via > 0) then
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then ui.sel = nil else ui.sel = { r, c } end
                ui.via = nil
                return true
            end
            if ui.sel then
                local cand = matching(s, ui)
                local k = #(ui.via or {}) + 2
                -- a unique move ending here (a shortcut past the in-between landings)
                local ends = {}
                for _, m in ipairs(cand) do local q = m.path[#m.path] if q[1] == r and q[2] == c then ends[#ends + 1] = m end end
                if #ends == 1 then ui.sel, ui.via = nil, nil return ends[1] end
                local next = {}
                for _, m in ipairs(cand) do local q = m.path[k] if q and q[1] == r and q[2] == c then next[#next + 1] = m end end
                if #next > 0 then
                    ui.via = ui.via or {}
                    ui.via[#ui.via + 1] = { r, c }
                    for _, m in ipairs(next) do if #m.path == #ui.via + 1 then ui.sel, ui.via = nil, nil return m end end
                    return true
                end
            end
            ui.sel, ui.via = nil, nil
            return true
        end,
    }
end
