-- Domineering: Place dominoes on the board — you vertical, the computer horizontal. Whoever can't place one loses
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.domineering = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("domineering")
    local N = st:readSetting("n", 6)
    local depth = st:readSetting("depth", 2)
    local B, G, over, turn
    local function reset() B = {} for r = 1, N do B[r] = {} end over, turn = false, 1 end
    local function moves(b, vert)
        local out = {}
        for r = 1, N do for c = 1, N do
            if not b[r][c] then
                if vert and r < N and not b[r + 1][c] then out[#out + 1] = { r, c } end
                if not vert and c < N and not b[r][c + 1] then out[#out + 1] = { r, c } end
            end
        end end
        return out
    end
    local function place(b, m, vert, v) b[m[1]][m[2]] = v; if vert then b[m[1] + 1][m[2]] = v else b[m[1]][m[2] + 1] = v end end
    local function search(b, d, cpu, alpha, beta)
        local mm = moves(b, not cpu)
        if #mm == 0 then return cpu and -1000 or 1000 end
        if d == 0 then return #moves(b, false) - #moves(b, true) end
        local best = cpu and -math.huge or math.huge
        for _, m in ipairs(mm) do
            place(b, m, not cpu, cpu and 2 or 1)
            local v = search(b, d - 1, not cpu, alpha, beta)
            place(b, m, not cpu, nil)
            if cpu then if v > best then best = v end if best > alpha then alpha = best end else if v < best then best = v end if best < beta then beta = best end end
            if alpha >= beta then break end
        end
        return best
    end
    local function aiMove()
        local mm = moves(B, false)
        if #mm == 0 then over = "The computer can't place a domino — you win! ★" return end
        local best, bm = -math.huge, nil
        for _, m in ipairs(mm) do
            place(B, m, false, 2)
            local v = search(B, depth, false, -math.huge, math.huge) + math.random() * 0.5
            place(B, m, false, nil)
            if v > best then best, bm = v, m end
        end
        place(B, bm, false, 2)
        if #moves(B, true) == 0 then over = "You can't place a domino — the computer wins." end
        turn = 1
    end
    local function status() G.set(over or string.format("Your move (vertical) · %d×%d · %s", N, N, ({ "easy", "medium", "hard" })[depth])) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            K.box(bb, x + ax, y + ay, gr.cell, gr.cell, K.rgb(0xF4, 0xF0, 0xE6), K.LIGHT, 1)
        end end
        local done = {}
        for r = 1, N do for c = 1, N do
            local v = B[r][c]
            if v and not done[r * 10 + c] then
                local ax, ay = gr.xy(r, c)
                if v == 1 then done[(r + 1) * 10 + c] = true; K.rrect(bb, x + ax + 6, y + ay + 6, gr.cell - 12, gr.cell * 2 - 12, K.C.blue, 12)
                else done[r * 10 + c + 1] = true; K.rrect(bb, x + ax + 6, y + ay + 6, gr.cell * 2 - 12, gr.cell - 12, K.C.red, 12) end
            end
        end end
    end
    local function tap(tx, ty)
        if over or turn ~= 1 then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if r == N then r = N - 1 end
        if B[r][c] or B[r + 1][c] then return end
        place(B, { r, c }, true, 1)
        turn = 2; status(); G.redraw()
        UIManager:scheduleIn(0.4, function() aiMove(); status(); G.redraw(over ~= false) end)
    end
    reset()
    -- take back: the position before your last move (and the computer's answer)
    local U = K.undo(function() return { B = B, turn = turn, over = over } end, 300, function(t) B, turn, over = t.B, t.turn, t.over end)
    reset = (function(f) return function(...) U.reset(); return f(...) end end)(reset)
    G = K.game{ keep = { app = "domineering",
        get = function() if over then return nil end if turn ~= 1 then return false end return { N = N, B = B } end,
        set = function(t) if t.N ~= N or type(t.B) ~= "table" then return false end B, turn, over = t.B, 1, false; for r = 1, N do B[r] = B[r] or {} end end },
        title = "Domineering", color = K.C.red, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = function() reset(); status(); G.redraw(true) end },
          { text = "Board…", callback = function() K.choose("Board", { "5×5", "6×6", "7×7", "8×8" }, function(i) N = i + 4; st:saveSetting("n", N); st:flush(); reset(); status(); G.redraw(true) end) end },
          { text = "Level…", callback = function() K.choose("Computer strength", { "Easy", "Medium", "Hard" }, function(i) depth = i; st:saveSetting("depth", i); st:flush(); status() end) end },
          { text = "Rules", callback = function() K.viewer("Domineering", "Take turns placing dominoes on empty squares. You always place them vertically (covering two squares, one above the other); the computer always places them horizontally.\n\nThe first player who cannot place a domino loses. Tap the top square of where your domino should go. A classic of combinatorial game theory.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_domineering", is_doc_only = false }
