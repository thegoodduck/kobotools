-- Breakthrough: A modern abstract race: march your pawns to the far side, capturing diagonally. AI with 3 levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.breakthrough = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("breakthrough")
    local depth = st:readSetting("depth", 2)
    local N = st:readSetting("n", 7)
    local B, sel, G, over, turn
    local function reset()
        B = {}
        for r = 1, N do B[r] = {} for c = 1, N do if r <= 2 then B[r][c] = 2 elseif r >= N - 1 then B[r][c] = 1 end end end
        sel, over, turn = nil, false, 1
    end
    local function movesFor(b, p)
        local dir = p == 1 and -1 or 1
        local out = {}
        for r = 1, N do for c = 1, N do if b[r][c] == p then
            local rr = r + dir
            if rr >= 1 and rr <= N then
                if not b[rr][c] then out[#out + 1] = { r, c, rr, c } end
                for _, dc in ipairs({ -1, 1 }) do
                    local cc = c + dc
                    if cc >= 1 and cc <= N and b[rr][cc] ~= p then out[#out + 1] = { r, c, rr, cc, cap = b[rr][cc] ~= nil } end
                end
            end
        end end end
        return out
    end
    local function winner(b)
        for c = 1, N do if b[1][c] == 1 then return 1 end if b[N][c] == 2 then return 2 end end
        local a, z = 0, 0
        for r = 1, N do for c = 1, N do if b[r][c] == 1 then a = a + 1 elseif b[r][c] == 2 then z = z + 1 end end end
        if a == 0 then return 2 end
        if z == 0 then return 1 end
    end
    local function evalB(b)
        local w = winner(b)
        if w == 2 then return 10000 elseif w == 1 then return -10000 end
        local s = 0
        for r = 1, N do for c = 1, N do
            local p = b[r][c]
            if p == 2 then s = s + 10 + (r - 1) ^ 2 * 0.6 elseif p == 1 then s = s - 10 - (N - r) ^ 2 * 0.6 end
        end end
        return s
    end
    local function apply(b, m) local n = {} for r = 1, N do n[r] = {} for c = 1, N do n[r][c] = b[r][c] end end n[m[3]][m[4]] = n[m[1]][m[2]]; n[m[1]][m[2]] = nil; return n end
    local function search(b, d, p, alpha, beta)
        if d == 0 or winner(b) then return evalB(b) end
        local ms = movesFor(b, p)
        if #ms == 0 then return p == 2 and -10000 or 10000 end
        table.sort(ms, function(a, z) return (a.cap and 1 or 0) > (z.cap and 1 or 0) end)
        if p == 2 then
            local best = -math.huge
            for _, m in ipairs(ms) do local v = search(apply(b, m), d - 1, 1, alpha, beta); if v > best then best = v end if best > alpha then alpha = best end if alpha >= beta then break end end
            return best
        else
            local best = math.huge
            for _, m in ipairs(ms) do local v = search(apply(b, m), d - 1, 2, alpha, beta); if v < best then best = v end if best < beta then beta = best end if alpha >= beta then break end end
            return best
        end
    end
    local function aiMove()
        local best, bm = -math.huge, nil
        for _, m in ipairs(movesFor(B, 2)) do
            local v = search(apply(B, m), depth, 1, -math.huge, math.huge) + math.random() * (depth == 1 and 20 or 1)
            if v > best then best, bm = v, m end
        end
        if bm then B = apply(B, bm) end
        turn = 1
        local w = winner(B)
        if w then over = w == 1 and "You broke through! ★" or "The computer broke through. New game to retry." end
    end
    local function status() G.set(over or string.format("%s · %d×%d · %s", turn == 1 and "Your move (blue, upwards)" or "Thinking…", N, N, ({ "easy", "medium", "hard" })[depth])) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local legal = {}
        if sel then for _, m in ipairs(movesFor(B, 1)) do if m[1] == sel[1] and m[2] == sel[2] then legal[m[3] * 10 + m[4]] = m.cap and "cap" or "move" end end end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            K.fill(bb, ax, ay, gr.cell, gr.cell, (r + c) % 2 == 0 and K.rgb(0xEE, 0xEE, 0xF6) or K.rgb(0xC8, 0xCC, 0xE0))
            local p = B[r][c]
            if p then
                local col = p == 1 and K.C.blue or K.C.red
                local cx, cy, s = ax + gr.cell / 2, ay + gr.cell / 2, gr.cell
                K.circle(bb, cx, cy - s * 0.18, s * 0.15, col)
                K.poly(bb, { cx - s * 0.12, cy - s * 0.05, cx + s * 0.12, cy - s * 0.05, cx + s * 0.25, cy + s * 0.3, cx - s * 0.25, cy + s * 0.3 }, col)
            end
            local l = legal[r * 10 + c]
            if l then K.ring(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.4, l == "cap" and K.C.red or K.C.green, 5) end
            if sel and sel[1] == r and sel[2] == c then K.border(bb, ax + 3, ay + 3, gr.cell - 6, gr.cell - 6, 5, K.C.yellow) end
        end end
    end
    local function tap(tx, ty)
        if over or turn ~= 1 then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if B[r][c] == 1 then sel = { r, c }; G.redraw() return end
        if sel then
            for _, m in ipairs(movesFor(B, 1)) do
                if m[1] == sel[1] and m[2] == sel[2] and m[3] == r and m[4] == c then
                    B = apply(B, m); sel = nil; turn = 2
                    local w = winner(B)
                    if w then over = "You broke through! ★"; status(); G.redraw(true) return end
                    status(); G.redraw()
                    UIManager:scheduleIn(0.4, function() aiMove(); status(); G.redraw(over ~= false) end)
                    return
                end
            end
        end
    end
    reset()
    -- take back: the position before your last move (and the computer's answer)
    local U = K.undo(function() return { B = B, turn = turn, over = over } end, 300, function(t) B, turn, over, sel = t.B, t.turn, t.over, nil end)
    reset = (function(f) return function(...) U.reset(); return f(...) end end)(reset)
    G = K.game{ keep = { app = "breakthrough",
        get = function() if over then return nil end if turn ~= 1 then return false end return { N = N, B = B } end,
        set = function(t) if t.N ~= N or type(t.B) ~= "table" or #t.B ~= N then return false end B, turn, over, sel = t.B, 1, false, nil end },
        title = "Breakthrough", color = K.C.indigo or K.C.navy, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = function() reset(); status(); G.redraw(true) end },
          { text = "Level…", callback = function() K.choose("Computer strength", { "Easy", "Medium", "Hard" }, function(i) depth = i; st:saveSetting("depth", i); st:flush(); status() end) end },
          { text = "Board…", callback = function() K.choose("Board size", { "6×6 (quick)", "7×7", "8×8 (classic)" }, function(i) N = i + 5; st:saveSetting("n", N); st:flush(); reset(); status(); G.redraw(true) end) end },
          { text = "Rules", callback = function() K.viewer("Breakthrough", "Each pawn moves one square forward — straight or diagonally — into an empty square. Captures are diagonal only, forwards. You can't capture straight ahead.\n\nThe first to get a pawn to the far row wins (or capture all the opponent's pawns). You are blue and move up the board.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_breakthrough", is_doc_only = false }
