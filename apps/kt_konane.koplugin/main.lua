-- Konane: Hawaiian checkers: jump and remove stones; whoever can't move loses. AI opponent, 3 levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.konane = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("konane")
    local depth = st:readSetting("depth", 2)
    local N = 6
    local B, sel, G, over, turn
    local function reset()
        B = {}
        for r = 1, N do B[r] = {} for c = 1, N do B[r][c] = ((r + c) % 2 == 0) and 1 or 2 end end
        -- opening: remove a centre pair
        local m = N / 2
        B[m][m] = nil; B[m][m + 1] = nil
        sel, over, turn = nil, false, 1
    end
    local function movesFor(b, p)
        local out = {}
        for r = 1, N do for c = 1, N do if b[r][c] == p then
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local rr, cc = r, c
                local caps = {}
                while true do
                    local mr, mc, jr, jc = rr + d[1], cc + d[2], rr + 2 * d[1], cc + 2 * d[2]
                    if jr < 1 or jr > N or jc < 1 or jc > N then break end
                    if b[mr][mc] ~= 3 - p or b[jr][jc] then break end
                    caps[#caps + 1] = { mr, mc }
                    rr, cc = jr, jc
                    local cp = {}
                    for i, q in ipairs(caps) do cp[i] = q end
                    out[#out + 1] = { r, c, rr, cc, caps = cp }
                end
            end
        end end end
        return out
    end
    local function apply(b, m)
        local n = {}
        for r = 1, N do n[r] = {} for c = 1, N do n[r][c] = b[r][c] end end
        n[m[3]][m[4]] = n[m[1]][m[2]]; n[m[1]][m[2]] = nil
        for _, q in ipairs(m.caps) do n[q[1]][q[2]] = nil end
        return n
    end
    local function search(b, d, p, alpha, beta)
        local ms = movesFor(b, p)
        if #ms == 0 then return p == 2 and -1000 or 1000 end
        if d == 0 then return #movesFor(b, 2) - #ms * (p == 1 and 1 or 0) - (p == 2 and #movesFor(b, 1) or 0) end
        if p == 2 then
            local best = -math.huge
            for _, m in ipairs(ms) do local v = search(apply(b, m), d - 1, 1, alpha, beta); if v > best then best = v end if best > alpha then alpha = best end if alpha >= beta then break end end
            return best
        end
        local best = math.huge
        for _, m in ipairs(ms) do local v = search(apply(b, m), d - 1, 2, alpha, beta); if v < best then best = v end if best < beta then beta = best end if alpha >= beta then break end end
        return best
    end
    local function aiMove()
        local ms = movesFor(B, 2)
        if #ms == 0 then over = "The computer can't move — you win! ★" return end
        local best, bm = -math.huge, nil
        for _, m in ipairs(ms) do
            local v = search(apply(B, m), depth * 2 - 1, 1, -math.huge, math.huge) + math.random() * (depth == 1 and 6 or 0.5)
            if v > best then best, bm = v, m end
        end
        B = apply(B, bm)
        turn = 1
        if #movesFor(B, 1) == 0 then over = "You have no moves — the computer wins." end
    end
    local function status() G.set(over or string.format("%s · you are black · %s", turn == 1 and "Your move" or "Thinking…", ({ "easy", "medium", "hard" })[depth])) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local dests = {}
        if sel then for _, m in ipairs(movesFor(B, 1)) do if m[1] == sel[1] and m[2] == sel[2] then dests[m[3] * 10 + m[4]] = true end end end
        K.fill(bb, x + gr.ox - 10, y + gr.oy - 10, gr.cell * N + 20, gr.cell * N + 20, K.rgb(0x8B, 0x5A, 0x2B))
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local cx, cy = ax + gr.cell / 2, ay + gr.cell / 2
            K.circle(bb, cx, cy, gr.cell * 0.12, K.rgb(0x5A, 0x38, 0x18))
            local p = B[r][c]
            if p == 1 then K.circle(bb, cx, cy, gr.cell * 0.38, K.rgb(0x20, 0x20, 0x28)); K.circle(bb, cx - gr.cell * 0.1, cy - gr.cell * 0.1, gr.cell * 0.08, K.rgb(0x70, 0x70, 0x80))
            elseif p == 2 then K.circle(bb, cx, cy, gr.cell * 0.38, K.rgb(0xF4, 0xF0, 0xE6)); K.ring(bb, cx, cy, gr.cell * 0.38, K.rgb(0xA0, 0x90, 0x80), 2) end
            if dests[r * 10 + c] then K.ring(bb, cx, cy, gr.cell * 0.3, K.C.green, 6) end
            if sel and sel[1] == r and sel[2] == c then K.ring(bb, cx, cy, gr.cell * 0.45, K.C.yellow, 6) end
        end end
    end
    local function tap(tx, ty)
        if over or turn ~= 1 then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if B[r][c] == 1 then sel = { r, c }; G.redraw() return end
        if sel then
            -- choose the shortest legal jump that lands here
            for _, m in ipairs(movesFor(B, 1)) do
                if m[1] == sel[1] and m[2] == sel[2] and m[3] == r and m[4] == c then
                    B = apply(B, m); sel = nil; turn = 2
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
    G = K.game{ keep = { app = "konane",
        get = function() if over then return nil end if turn ~= 1 then return false end return { N = N, B = B } end,
        set = function(t) if type(t.B) ~= "table" or (t.N ~= 6 and t.N ~= 8) or #t.B ~= t.N then return false end N, B, turn, over, sel = t.N, t.B, 1, false, nil end },
        title = "Konane", color = K.C.brown, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = function() reset(); status(); G.redraw(true) end },
          { text = "Level…", callback = function() K.choose("Computer strength", { "Easy", "Medium", "Hard" }, function(i) depth = i; st:saveSetting("depth", i); st:flush(); status() end) end },
          { text = "Board…", callback = function() K.choose("Board", { "6×6", "8×8" }, function(i) N = i == 1 and 6 or 8; reset(); status(); G.redraw(true) end) end },
          { text = "Rules", callback = function() K.viewer("Konane", "An ancient Hawaiian game. The board starts full of alternating black and white stones, with two removed from the middle.\n\nOn your turn, jump one of your stones over an adjacent opponent stone (up, down, left or right — never diagonally) into an empty point, removing the jumped stone. You may continue jumping in the same straight line.\n\nThere are no draws: the first player who cannot move loses. You play black.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_konane", is_doc_only = false }
