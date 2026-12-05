-- Brandubh: Irish Viking chess on a 7×7 board: escort the king to a corner, or capture him. AI opponent
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.brandubh = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("brandubh")
    local side = st:readSetting("side", "def")
    local depth = st:readSetting("depth", 2)
    local N = 7
    local B, sel, turn, G, over
    local function isCorner(r, c) return (r == 1 or r == N) and (c == 1 or c == N) end
    local function isThrone(r, c) return r == 4 and c == 4 end
    local function reset()
        B = {}
        for r = 1, N do B[r] = {} end
        B[4][4] = "K"
        for _, p in ipairs({ { 3, 4 }, { 5, 4 }, { 4, 3 }, { 4, 5 } }) do B[p[1]][p[2]] = "d" end
        for _, p in ipairs({ { 1, 4 }, { 2, 4 }, { 6, 4 }, { 7, 4 }, { 4, 1 }, { 4, 2 }, { 4, 6 }, { 4, 7 } }) do B[p[1]][p[2]] = "a" end
        sel, turn, over = nil, "att", false
    end
    local function owner(p) if p == "a" then return "att" elseif p == "d" or p == "K" then return "def" end end
    local function moves(b, who)
        local out = {}
        for r = 1, N do for c = 1, N do if owner(b[r][c]) == who then
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local rr, cc = r + d[1], c + d[2]
                while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not b[rr][cc] do
                    if (not isCorner(rr, cc) and not isThrone(rr, cc)) or b[r][c] == "K" then out[#out + 1] = { r, c, rr, cc } end
                    rr, cc = rr + d[1], cc + d[2]
                end
            end
        end end end
        return out
    end
    local function hostile(b, r, c, forWho)
        if r < 1 or r > N or c < 1 or c > N then return false end
        if isCorner(r, c) or (isThrone(r, c) and not b[r][c]) then return true end
        local p = b[r][c]
        return p and owner(p) == forWho
    end
    local function apply(b, m)
        local n = {}
        for r = 1, N do n[r] = {} for c = 1, N do n[r][c] = b[r][c] end end
        local p = n[m[1]][m[2]]
        n[m[3]][m[4]] = p; n[m[1]][m[2]] = nil
        local who = owner(p)
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local r1, c1 = m[3] + d[1], m[4] + d[2]
            local q = r1 >= 1 and r1 <= N and c1 >= 1 and c1 <= N and n[r1][c1]
            if q and owner(q) ~= who then
                if q == "K" then
                    -- the king is captured when surrounded on all four sides (or 3 sides + throne/edge corner)
                    local surround = 0
                    for _, e in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                        local r2, c2 = r1 + e[1], c1 + e[2]
                        if r2 < 1 or r2 > N or c2 < 1 or c2 > N then surround = surround + 0
                        elseif n[r2][c2] == "a" or isThrone(r2, c2) then surround = surround + 1 end
                    end
                    if surround >= 4 or (surround >= 2 and not isThrone(r1, c1) and math.abs(r1 - 4) + math.abs(c1 - 4) > 1 and hostile(n, r1 + d[1], c1 + d[2], who)) then n[r1][c1] = nil end
                elseif hostile(n, r1 + d[1], c1 + d[2], who) then n[r1][c1] = nil end
            end
        end
        return n
    end
    local function winner(b)
        local kr, kc
        local att = 0
        for r = 1, N do for c = 1, N do if b[r][c] == "K" then kr, kc = r, c elseif b[r][c] == "a" then att = att + 1 end end end
        if not kr then return "att" end
        if isCorner(kr, kc) then return "def" end
        if att == 0 then return "def" end
    end
    local function evalB(b)
        local w = winner(b)
        if w == "def" then return -1000 elseif w == "att" then return 1000 end
        local kr, kc, s = 4, 4, 0
        for r = 1, N do for c = 1, N do local p = b[r][c]; if p == "K" then kr, kc = r, c elseif p == "a" then s = s + 6 elseif p == "d" then s = s - 9 end end end
        local dist = math.min(math.abs(kr - 1), math.abs(kr - N)) + math.min(math.abs(kc - 1), math.abs(kc - N))
        return s + dist * 4
    end
    local function search(b, d, who, alpha, beta)
        if d == 0 or winner(b) then return evalB(b) end
        local ms = moves(b, who)
        if #ms == 0 then return who == "att" and -900 or 900 end
        if who == "att" then
            local best = -math.huge
            for _, m in ipairs(ms) do local v = search(apply(b, m), d - 1, "def", alpha, beta); if v > best then best = v end if best > alpha then alpha = best end if alpha >= beta then break end end
            return best
        else
            local best = math.huge
            for _, m in ipairs(ms) do local v = search(apply(b, m), d - 1, "att", alpha, beta); if v < best then best = v end if best < beta then beta = best end if alpha >= beta then break end end
            return best
        end
    end
    local function checkEnd()
        local w = winner(B)
        if w then over = (w == side) and "You win! ★" or "The computer wins this time." end
        if not over and #moves(B, turn) == 0 then over = (turn == side) and "You have no moves — you lose." or "The computer is stuck — you win! ★" end
    end
    local function aiMove()
        if over then return end
        local me = turn
        local best, bm = (me == "att") and -math.huge or math.huge, nil
        for _, m in ipairs(moves(B, me)) do
            local v = search(apply(B, m), depth, me == "att" and "def" or "att", -math.huge, math.huge) + (math.random() - 0.5) * (depth == 1 and 8 or 1)
            if (me == "att" and v > best) or (me ~= "att" and v < best) then best, bm = v, m end
        end
        if bm then B = apply(B, bm) end
        turn = (me == "att") and "def" or "att"
        checkEnd()
    end
    local function status() G.set(over or string.format("%s · you play %s · %s", turn == side and "Your move" or "Thinking…", side == "def" and "the king (white)" or "the attackers (dark)", ({ "easy", "medium", "hard" })[depth])) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local legal = {}
        if sel then for _, m in ipairs(moves(B, side)) do if m[1] == sel[1] and m[2] == sel[2] then legal[m[3] * 10 + m[4]] = true end end end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local bg = (r + c) % 2 == 0 and K.rgb(0xE8, 0xD8, 0xB0) or K.rgb(0xDC, 0xC8, 0x98)
            if isCorner(r, c) or isThrone(r, c) then bg = K.rgb(0xB0, 0x70, 0x40) end
            K.fill(bb, ax, ay, gr.cell, gr.cell, bg)
            local p = B[r][c]
            local cx, cy = ax + gr.cell / 2, ay + gr.cell / 2
            if p == "a" then K.circle(bb, cx, cy, gr.cell * 0.36, K.rgb(0x30, 0x28, 0x40))
            elseif p == "d" then K.circle(bb, cx, cy, gr.cell * 0.36, K.WHITE); K.ring(bb, cx, cy, gr.cell * 0.36, K.DARK, 3)
            elseif p == "K" then K.circle(bb, cx, cy, gr.cell * 0.4, K.C.yellow); K.ring(bb, cx, cy, gr.cell * 0.4, K.C.brown, 4); K.drawText(bb, "♚", math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, K.C.brown) end
            if legal[r * 10 + c] then K.circle(bb, cx, cy, gr.cell * 0.12, K.C.green) end
            if sel and sel[1] == r and sel[2] == c then K.ring(bb, cx, cy, gr.cell * 0.46, K.C.blue, 6) end
        end end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 3, K.DARK)
    end
    local function tap(tx, ty)
        if over or turn ~= side then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if B[r][c] and owner(B[r][c]) == side then sel = { r, c }; G.redraw() return end
        if sel then
            for _, m in ipairs(moves(B, side)) do
                if m[1] == sel[1] and m[2] == sel[2] and m[3] == r and m[4] == c then
                    B = apply(B, m); sel = nil
                    turn = side == "att" and "def" or "att"
                    checkEnd(); status(); G.redraw(over ~= false)
                    if not over then UIManager:scheduleIn(0.4, function() aiMove(); status(); G.redraw(over ~= false) end) end
                    return
                end
            end
        end
    end
    local function newGame() reset(); status(); G.redraw(true); if side ~= "att" then UIManager:scheduleIn(0.5, function() aiMove(); status(); G.redraw() end) end end
    reset()
    -- take back: the position before your last move (and the computer's answer)
    local U = K.undo(function() return { B = B, turn = turn, over = over } end, 300, function(t) B, turn, over, sel = t.B, t.turn, t.over, nil end)
    reset = (function(f) return function(...) U.reset(); return f(...) end end)(reset)
    G = K.game{ keep = { app = "brandubh",
        get = function() if over then return nil end if turn ~= side then return false end return { side = side, B = B, turn = turn } end,
        set = function(t) if t.side ~= side or type(t.B) ~= "table" or #t.B ~= N then return false end B, turn, over, sel = t.B, t.turn, false, nil end },
        title = "Brandubh", color = K.C.brown, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if turn ~= side then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = newGame },
          { text = "Play as…", callback = function() K.choose("Play as", { "Defenders (escort the king)", "Attackers (capture the king)" }, function(i) side = i == 1 and "def" or "att"; st:saveSetting("side", side); st:flush(); newGame() end) end },
          { text = "Level…", callback = function() K.choose("Computer strength", { "Easy", "Medium", "Hard" }, function(i) depth = i; st:saveSetting("depth", i); st:flush(); status() end) end },
          { text = "Rules", callback = function() K.viewer("Brandubh", "A 'tafl' game played in Ireland a thousand years ago.\n\nAll pieces move like rooks: any distance in a straight line. Only the king may stop on the centre throne or the four corner squares.\n\nCapture an enemy piece by sandwiching it between two of yours (corners and the empty throne count as hostile).\n\nDefenders (white + king) win if the king reaches a corner. Attackers (dark) win by surrounding the king. Attackers move first.") end } } } }
    status(); G.show()
    if turn ~= side then UIManager:scheduleIn(0.5, function() aiMove(); status(); G.redraw() end) end
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_brandubh", is_doc_only = false }
