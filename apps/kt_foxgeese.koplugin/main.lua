-- Fox & Geese: Classic hunt game on a cross board: trap the fox with 15 geese, or play the fox. Three difficulty levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.foxgeese = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local st = K.settings("foxgeese")
    local side = st:readSetting("side", "geese")
    local depth = st:readSetting("depth", 2)
    local VALID = {}
    for r = 1, 7 do VALID[r] = {} for c = 1, 7 do VALID[r][c] = (r >= 3 and r <= 5) or (c >= 3 and c <= 5) end end
    local function diag(r, c) return (r + c) % 2 == 0 end
    local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
    local function ok(r, c) return r >= 1 and r <= 7 and c >= 1 and c <= 7 and VALID[r][c] end
    local function linked(r, c, d) if d[1] ~= 0 and d[2] ~= 0 then return diag(r, c) end return true end
    local B, fox, turn, sel, G, over, msg
    local function reset()
        B = {}
        for r = 1, 7 do B[r] = {} end
        for r = 5, 7 do for c = 1, 7 do if ok(r, c) then B[r][c] = "g" end end end
        for c = 1, 7 do if ok(4, c) and (c == 1 or c == 7) then B[4][c] = "g" end end
        fox = { 3, 4 }; B[3][4] = "f"
        turn, sel, over, msg = "fox", nil, false, nil
    end
    local function geeseCount(b) local n = 0 for r = 1, 7 do for c = 1, 7 do if b[r][c] == "g" then n = n + 1 end end end return n end
    local function foxMoves(b, f)
        local mv = {}
        for _, d in ipairs(DIRS) do
            if linked(f[1], f[2], d) then
                local r, c = f[1] + d[1], f[2] + d[2]
                if ok(r, c) then
                    if not b[r][c] then mv[#mv + 1] = { r, c }
                    elseif b[r][c] == "g" and linked(r, c, d) then
                        local r2, c2 = r + d[1], c + d[2]
                        if ok(r2, c2) and not b[r2][c2] then mv[#mv + 1] = { r2, c2, cap = { r, c } } end
                    end
                end
            end
        end
        return mv
    end
    local function geeseMoves(b)
        local mv = {}
        for r = 1, 7 do for c = 1, 7 do if b[r][c] == "g" then
            for _, d in ipairs({ { -1, 0 }, { 0, 1 }, { 0, -1 } }) do -- geese never move backwards (down)
                local r2, c2 = r + d[1], c + d[2]
                if ok(r2, c2) and not b[r2][c2] then mv[#mv + 1] = { r, c, r2, c2 } end
            end
        end end end
        return mv
    end
    local function copyB(b) local n = {} for r = 1, 7 do n[r] = {} for c = 1, 7 do n[r][c] = b[r][c] end end return n end
    local function evaluate(b, f)
        local g = geeseCount(b)
        local fm = #foxMoves(b, f)
        if fm == 0 then return 1000 end
        if g < 6 then return -1000 end
        -- geese want: many geese, fox low mobility, fox pushed up
        return g * 30 - fm * 12 - (7 - f[1]) * 2
    end
    local function search(b, f, d, foxTurn, alpha, beta)
        local fm = foxMoves(b, f)
        if #fm == 0 then return 1000 end
        if geeseCount(b) < 6 then return -1000 end
        if d == 0 then return evaluate(b, f) end
        if foxTurn then
            local best = math.huge
            for _, m in ipairs(fm) do
                local nb = copyB(b); nb[f[1]][f[2]] = nil; nb[m[1]][m[2]] = "f"
                if m.cap then nb[m.cap[1]][m.cap[2]] = nil end
                local v = search(nb, { m[1], m[2] }, d - 1, false, alpha, beta)
                if v < best then best = v end
                if best < beta then beta = best end
                if alpha >= beta then break end
            end
            return best
        else
            local gm = geeseMoves(b)
            if #gm == 0 then return -1000 end
            local best = -math.huge
            for _, m in ipairs(gm) do
                local nb = copyB(b); nb[m[1]][m[2]] = nil; nb[m[3]][m[4]] = "g"
                local v = search(nb, f, d - 1, true, alpha, beta)
                if v > best then best = v end
                if best > alpha then alpha = best end
                if alpha >= beta then break end
            end
            return best
        end
    end
    local function checkEnd()
        if #foxMoves(B, fox) == 0 then over = true; msg = "The fox is trapped — geese win!" return true end
        if geeseCount(B) < 6 then over = true; msg = "Too few geese left — the fox wins!" return true end
        if turn == "geese" and #geeseMoves(B) == 0 then over = true; msg = "The geese cannot move — the fox wins!" return true end
        return false
    end
    local function status()
        if over then G.set(msg) return end
        local you = (turn == side) and "Your move" or "Thinking…"
        G.set(string.format("%s (%s) · geese left %d · %s", you, turn, geeseCount(B), ({ "easy", "medium", "hard" })[depth]))
    end
    local function aiMove()
        if over then return end
        local jitter = depth == 1 and 25 or 2
        if turn == "fox" then
            local best, bm = math.huge, nil
            for _, m in ipairs(foxMoves(B, fox)) do
                local nb = copyB(B); nb[fox[1]][fox[2]] = nil; nb[m[1]][m[2]] = "f"
                if m.cap then nb[m.cap[1]][m.cap[2]] = nil end
                local v = search(nb, { m[1], m[2] }, depth * 2 - 1, false, -math.huge, math.huge) + math.random() * jitter
                if v < best then best, bm = v, m end
            end
            if bm then
                B[fox[1]][fox[2]] = nil; B[bm[1]][bm[2]] = "f"; fox = { bm[1], bm[2] }
                if bm.cap then B[bm.cap[1]][bm.cap[2]] = nil end
            end
            turn = "geese"
        else
            local best, bm = -math.huge, nil
            for _, m in ipairs(geeseMoves(B)) do
                local nb = copyB(B); nb[m[1]][m[2]] = nil; nb[m[3]][m[4]] = "g"
                local v = search(nb, fox, depth * 2 - 1, true, -math.huge, math.huge) + math.random() * jitter
                if v > best then best, bm = v, m end
            end
            if bm then B[bm[1]][bm[2]] = nil; B[bm[3]][bm[4]] = "g" end
            turn = "fox"
        end
        checkEnd()
    end
    local function geom(w, h) local cell = math.floor(math.min(w, h) / 7); return cell, math.floor((w - cell * 7) / 2), math.floor((h - cell * 7) / 2) end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        ox, oy = x + ox, y + oy
        K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xF0, 0xD8))
        local function ctr(r, c) return ox + (c - 0.5) * cell, oy + (r - 0.5) * cell end
        for r = 1, 7 do for c = 1, 7 do if ok(r, c) then
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }) do
                local r2, c2 = r + d[1], c + d[2]
                if ok(r2, c2) and linked(r, c, d) then local x1, y1 = ctr(r, c); local x2, y2 = ctr(r2, c2); K.line(bb, x1, y1, x2, y2, 3, K.rgb(0x90, 0x80, 0x60)) end
            end
        end end end
        local targets = {}
        if sel and side == "fox" then for _, m in ipairs(foxMoves(B, fox)) do targets[m[1] * 10 + m[2]] = true end end
        if sel and side == "geese" then for _, m in ipairs(geeseMoves(B)) do if m[1] == sel[1] and m[2] == sel[2] then targets[m[3] * 10 + m[4]] = true end end end
        for r = 1, 7 do for c = 1, 7 do if ok(r, c) then
            local cx, cy = ctr(r, c)
            local p = B[r][c]
            if p == "g" then
                K.circle(bb, cx, cy, cell * 0.36, K.WHITE); K.ring(bb, cx, cy, cell * 0.36, K.DARK, 3)
                K.poly(bb, { cx + cell * 0.12, cy - cell * 0.05, cx + cell * 0.3, cy, cx + cell * 0.12, cy + cell * 0.05 }, K.C.orange)
            elseif p == "f" then
                K.circle(bb, cx, cy, cell * 0.4, K.C.orange); K.ring(bb, cx, cy, cell * 0.4, K.C.brown, 4)
                K.poly(bb, { cx - cell * 0.3, cy - cell * 0.2, cx - cell * 0.15, cy - cell * 0.45, cx - cell * 0.05, cy - cell * 0.25 }, K.C.brown)
                K.poly(bb, { cx + cell * 0.3, cy - cell * 0.2, cx + cell * 0.15, cy - cell * 0.45, cx + cell * 0.05, cy - cell * 0.25 }, K.C.brown)
                K.circle(bb, cx, cy + cell * 0.1, cell * 0.08, K.BLACK)
            else K.circle(bb, cx, cy, cell * 0.1, K.rgb(0x90, 0x80, 0x60)) end
            if targets[r * 10 + c] then K.ring(bb, cx, cy, cell * 0.3, K.C.green, 6) end
            if sel and sel[1] == r and sel[2] == c then K.ring(bb, cx, cy, cell * 0.46, K.C.blue, 6) end
        end end end
    end
    local function afterHuman()
        if checkEnd() then status(); G.redraw(true) return end
        status(); G.redraw()
        UIManager:scheduleIn(0.3, function() aiMove(); sel = nil; status(); G.redraw(over) end)
    end
    local function tap(tx, ty)
        if over or turn ~= side then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if not ok(r, c) then return end
        if side == "fox" then
            if B[r][c] == "f" then sel = { r, c } G.redraw() return end
            for _, m in ipairs(foxMoves(B, fox)) do if m[1] == r and m[2] == c then
                B[fox[1]][fox[2]] = nil; B[r][c] = "f"; fox = { r, c }
                if m.cap then B[m.cap[1]][m.cap[2]] = nil end
                turn = "geese"; sel = nil; afterHuman() return
            end end
        else
            if B[r][c] == "g" then sel = { r, c } G.redraw() return end
            if sel then for _, m in ipairs(geeseMoves(B)) do if m[1] == sel[1] and m[2] == sel[2] and m[3] == r and m[4] == c then
                B[sel[1]][sel[2]] = nil; B[r][c] = "g"; turn = "fox"; sel = nil; afterHuman() return
            end end end
        end
    end
    local function newGame()
        reset(); status(); G.redraw(true)
        if side == "geese" then UIManager:scheduleIn(0.3, function() aiMove(); status(); G.redraw() end) end
    end
    reset()
    -- take back: the position before your last move (and the computer's answer)
    local U = K.undo(function() return { B = B, fox = fox, turn = turn, over = over, msg = msg } end, 300, function(t) B, fox, turn, over, msg, sel = t.B, t.fox, t.turn, t.over, t.msg, nil end)
    reset = (function(f) return function(...) U.reset(); return f(...) end end)(reset)
    G = K.game{ keep = { app = "foxgeese",
        get = function() if over then return nil end if turn ~= side then return false end return { side = side, B = B, fox = fox, turn = turn, msg = msg } end,
        set = function(t) if t.side ~= side or type(t.B) ~= "table" or type(t.fox) ~= "table" then return false end B, fox, turn, msg, over, sel = t.B, t.fox, t.turn, t.msg, false, nil end },
        title = "Fox & Geese", color = K.C.brown, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if turn ~= side then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = newGame },
          { text = "Play as…", callback = function() K.choose("Play as", { "Geese (trap the fox)", "Fox (eat the geese)" }, function(i) side = i == 1 and "geese" or "fox"; st:saveSetting("side", side); st:flush(); newGame() end) end },
          { text = "Level…", callback = function() K.choose("Difficulty", { "Easy", "Medium", "Hard" }, function(i) depth = i; st:saveSetting("depth", i); st:flush(); status() end) end },
          { text = "Rules", callback = function() K.viewer("Fox & Geese", "An old European hunt game.\n\nThe fox moves one step along any line, and captures by jumping over a goose to an empty point straight beyond it.\n\nGeese move one step forwards (up) or sideways, never backwards, and cannot jump.\n\nThe geese win by trapping the fox so it cannot move. The fox wins by capturing geese until fewer than 6 remain.\n\nThe fox moves first. Tap a piece, then a highlighted point.") end } } } }
    status(); G.show()
    if turn ~= side then UIManager:scheduleIn(0.5, function() aiMove(); status(); G.redraw() end) end
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_foxgeese", is_doc_only = false }
