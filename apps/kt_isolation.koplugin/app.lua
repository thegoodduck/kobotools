-- Isolation: Move like a king; every square you leave crumbles away. Trap the computer before it traps you. 3 levels
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("isolation")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local depth = st:readSetting("depth", 2)
    if not okn(depth, 1, 3) then depth = 2 end -- a damaged setting goes back to the default
    -- ENGINE START
    local N = 7
    local B, pos, turn, G, over
    local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
    local function reset()
        B = {}
        for r = 1, N do B[r] = {} for c = 1, N do B[r][c] = true end end
        pos = { { N, math.ceil(N / 2) }, { 1, math.ceil(N / 2) } }
        turn, over = 1, false
    end
    local function moves(b, p, other)
        local out = {}
        for _, d in ipairs(DIRS) do
            local r, c = p[1] + d[1], p[2] + d[2]
            if r >= 1 and r <= N and c >= 1 and c <= N and b[r][c] and not (r == other[1] and c == other[2]) then out[#out + 1] = { r, c } end
        end
        return out
    end
    local function search(b, me, you, d, maxing, alpha, beta)
        local mm = moves(b, me, you)
        if #mm == 0 then return maxing and -1000 or 1000 end
        if d == 0 then local ym = #moves(b, you, me); return maxing and (#mm - ym * 1.5) or (ym * 1.5 - #mm) end
        local best = maxing and -math.huge or math.huge
        for _, m in ipairs(mm) do
            b[me[1]][me[2]] = false
            local v = search(b, you, m, d - 1, not maxing, alpha, beta)
            b[me[1]][me[2]] = true
            if maxing then if v > best then best = v end if best > alpha then alpha = best end else if v < best then best = v end if best < beta then beta = best end end
            if alpha >= beta then break end
        end
        return best
    end
    -- ENGINE END
    local function checkEnd()
        local p = turn
        if #moves(B, pos[p], pos[3 - p]) == 0 then over = p == 1 and "You're trapped — the computer wins." or "The computer is trapped — you win! ★" end
    end
    local function aiMove()
        if over then return end
        local best, bm = -math.huge, nil
        for _, m in ipairs(moves(B, pos[2], pos[1])) do
            B[pos[2][1]][pos[2][2]] = false
            local v = search(B, pos[1], m, depth * 2, false, -math.huge, math.huge) + math.random() * (depth == 1 and 3 or 0.2)
            B[pos[2][1]][pos[2][2]] = true
            if v > best then best, bm = v, m end
        end
        if bm then B[pos[2][1]][pos[2][2]] = false; pos[2] = bm end
        turn = 1
        checkEnd()
    end
    local function status() G.set(over or string.format("%s · you are blue · %s", turn == 1 and "Your move" or "Thinking…", ({ "easy", "medium", "hard" })[depth])) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local legal = {}
        if turn == 1 and not over then for _, m in ipairs(moves(B, pos[1], pos[2])) do legal[m[1] * 10 + m[2]] = true end end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            if B[r][c] then K.rbox(bb, ax + 4, ay + 4, gr.cell - 8, gr.cell - 8, legal[r * 10 + c] and K.C.lgreen or K.rgb(0xE8, 0xE0, 0xD0), K.rgb(0xA0, 0x90, 0x70), 2, 10)
            else K.fill(bb, ax + 4, ay + 4, gr.cell - 8, gr.cell - 8, K.rgb(0x30, 0x30, 0x38)) end
        end end
        for p = 1, 2 do local ax, ay = gr.xy(pos[p][1], pos[p][2]); K.circle(bb, x + ax + gr.cell / 2, y + ay + gr.cell / 2, gr.cell * 0.36, p == 1 and K.C.blue or K.C.red) end
    end
    local function tap(tx, ty)
        if over or turn ~= 1 then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        for _, m in ipairs(moves(B, pos[1], pos[2])) do
            if m[1] == r and m[2] == c then
                B[pos[1][1]][pos[1][2]] = false; pos[1] = m; turn = 2
                checkEnd(); status(); G.redraw()
                if not over then UIManager:scheduleIn(0.4, function() aiMove(); status(); G.redraw(over ~= false) end) end
                return
            end
        end
    end
    reset()
    -- take back: the position before your last move (and the computer's answer)
    local U = K.undo(function() return { B = B, pos = pos, turn = turn, over = over } end, 300, function(t) B, pos, turn, over = t.B, t.pos, t.turn, t.over end)
    reset = (function(f) return function(...) U.reset(); return f(...) end end)(reset)
    G = K.game{ keep = { app = "isolation",
        get = function() if over then return nil end if turn ~= 1 then return false end return { B = B, pos = pos } end,
        set = function(t)
            -- a damaged saved game is checked whole before use (ktkit then starts a new one)
            if type(t.B) ~= "table" or #t.B ~= N or type(t.pos) ~= "table" then return false end
            for r = 1, N do
                if type(t.B[r]) ~= "table" then return false end
                for c = 1, N do if type(t.B[r][c]) ~= "boolean" then return false end end
            end
            for p = 1, 2 do local q = t.pos[p] if type(q) ~= "table" or not okn(q[1], 1, N) or not okn(q[2], 1, N) then return false end end
            B, pos, turn, over = t.B, t.pos, 1, false
        end },
        title = "Isolation", color = K.C.blue, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = function() reset(); status(); G.redraw(true) end },
          { text = "Level…", callback = function() K.choose("Computer strength", { "Easy", "Medium", "Hard" }, function(i) depth = i; st:saveSetting("depth", i); st:flush(); status() end) end },
          { text = "Rules", callback = function() K.viewer("Isolation", "Each turn, move your piece one square in any direction, like a chess king, onto a square that still exists and isn't occupied. The square you leave crumbles and can never be used again.\n\nWhoever cannot move on their turn loses. Green squares are your legal moves.") end } } } }
    status(); G.show()
end
