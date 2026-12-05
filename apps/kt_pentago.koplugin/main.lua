-- Pentago: Place a marble, then twist a quadrant. Five in a row wins. vs CPU
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pentago = function(on_close)
    local K = require("ktkit")
    K.seed()
    local b, phase, turn, G, winner
    local function setup() b = {} for i = 1, 36 do b[i] = 0 end phase, turn, winner = "place", 1, nil end
    local function at(r, c) return b[(r - 1) * 6 + c] end
    local function rotate(bd, q, cw)
        local r0, c0 = (q > 2) and 3 or 0, (q % 2 == 0) and 3 or 0
        local t = {}
        for r = 1, 3 do for c = 1, 3 do t[(r - 1) * 3 + c] = bd[(r0 + r - 1) * 6 + c0 + c] end end
        for r = 1, 3 do for c = 1, 3 do
            local nr, nc
            if cw then nr, nc = c, 4 - r else nr, nc = 4 - c, r end
            bd[(r0 + nr - 1) * 6 + c0 + nc] = t[(r - 1) * 3 + c]
        end end
    end
    local function five(bd, p)
        for r = 1, 6 do for c = 1, 6 do
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }) do
                local ok = true
                for k = 0, 4 do
                    local rr, cc = r + d[1] * k, c + d[2] * k
                    if rr < 1 or rr > 6 or cc < 1 or cc > 6 or bd[(rr - 1) * 6 + cc] ~= p then ok = false break end
                end
                if ok then return true end
            end
        end end
        return false
    end
    local function score(bd, p)
        local s = 0
        for r = 1, 6 do for c = 1, 6 do for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }) do
            local mine, theirs = 0, 0
            for k = 0, 4 do local rr, cc = r + d[1] * k, c + d[2] * k
                if rr < 1 or rr > 6 or cc < 1 or cc > 6 then mine = -99 break end
                local v = bd[(rr - 1) * 6 + cc]
                if v == p then mine = mine + 1 elseif v ~= 0 then theirs = theirs + 1 end
            end
            if mine > 0 and theirs == 0 then s = s + mine * mine elseif mine == 0 and theirs > 0 then s = s - theirs * theirs * 1.2 end
        end end end
        return s
    end
    local function checkEnd()
        local w1, w2 = five(b, 1), five(b, 2)
        if w1 and w2 then winner = 3 elseif w1 then winner = 1 elseif w2 then winner = 2 end
        local full = true for i = 1, 36 do if b[i] == 0 then full = false end end
        if not winner and full then winner = 3 end
        return winner
    end
    local function status()
        if winner then G.set(winner == 1 and "You win!" or (winner == 2 and "Computer wins." or "Draw!")) return end
        G.set(turn == 1 and (phase == "place" and "Place a white marble" or "Now twist a quadrant (buttons below)") or "Computer thinking…")
    end
    local function cpu()
        local best, bs
        for i = 1, 36 do if b[i] == 0 then
            for q = 1, 4 do for _, cw in ipairs({ true, false }) do
                local t = K.copy(b)
                t[i] = 2
                rotate(t, q, cw)
                local sc
                if five(t, 2) and not five(t, 1) then sc = 1e6 elseif five(t, 1) then sc = -1e6 else sc = score(t, 2) + math.random() end
                if not bs or sc > bs then best, bs = { i, q, cw }, sc end
            end end
        end end
        if best then b[best[1]] = 2; rotate(b, best[2], best[3]) end
        checkEnd(); turn = 1; phase = "place"; status(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local S = math.min(w, h)
        local ox, oy = x + math.floor((w - S) / 2), y + math.floor((h - S) / 2)
        local qs = math.floor(S / 2)
        local cs = math.floor((qs - 20) / 3)
        for q = 1, 4 do
            local qx, qy = ox + ((q - 1) % 2) * qs, oy + math.floor((q - 1) / 2) * qs
            K.rbox(bb, qx + 6, qy + 6, qs - 12, qs - 12, K.C.red, K.BLACK, 3, 30)
            K.drawText(bb, tostring(q), 22, qx + 10, qy + 8, 40, 30, K.WHITE, true)
        end
        for r = 1, 6 do for c = 1, 6 do
            local q = (r > 3 and 2 or 0) + (c > 3 and 2 or 1)
            local qx, qy = ox + ((q - 1) % 2) * qs, oy + math.floor((q - 1) / 2) * qs
            local cx = qx + 10 + ((c - 1) % 3) * cs + cs / 2
            local cy = qy + 10 + ((r - 1) % 3) * cs + cs / 2
            local v = at(r, c)
            if v == 0 then
                -- empty hole: a small light dimple, so it can't be mistaken for a black marble in grey
                K.disc(bb, cx, cy, cs * 0.2, K.rgb(0xF4, 0xB0, 0xB0), K.rgb(0x70, 0x10, 0x10), 3)
            else
                K.disc(bb, cx, cy, cs * 0.38, v == 1 and K.WHITE or K.BLACK, K.BLACK, 3)
            end
        end end
    end
    local function tap(tx, ty)
        if turn ~= 1 or phase ~= "place" or winner then return end
        local S = math.min(G.bw, G.bh)
        local ox, oy = math.floor((G.bw - S) / 2), math.floor((G.bh - S) / 2)
        local qs = math.floor(S / 2)
        local cs = math.floor((qs - 20) / 3)
        local qc, qr = math.floor((tx - ox) / qs), math.floor((ty - oy) / qs)
        if qc < 0 or qc > 1 or qr < 0 or qr > 1 then return end
        local c = qc * 3 + math.floor((tx - ox - qc * qs - 10) / cs) + 1
        local r = qr * 3 + math.floor((ty - oy - qr * qs - 10) / cs) + 1
        if r < 1 or r > 6 or c < 1 or c > 6 or at(r, c) ~= 0 then return end
        b[(r - 1) * 6 + c] = 1
        phase = "twist"
        if checkEnd() then status(); G.redraw(true) return end
        status(); G.redraw()
    end
    local function twist(q, cw)
        if turn ~= 1 or phase ~= "twist" or winner then return end
        rotate(b, q, cw)
        if checkEnd() then status(); G.redraw(true) return end
        turn = 2; status(); G.redraw()
        require("ui/uimanager"):scheduleIn(0.8, cpu)
    end
    setup()
    -- take back: restores the position before your last move (and the computer's answer to it)
    local U = K.undo(function() return { b = b, phase = phase, turn = turn, winner = winner } end, 300, function(t) b, phase, turn, winner = t.b, t.phase, t.turn, t.winner end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup)
    twist = U.wrap(twist)
    local row = {}
    for q = 1, 4 do row[#row + 1] = { text = q .. " R", callback = function() twist(q, true) end }; row[#row + 1] = { text = q .. " L", callback = function() twist(q, false) end } end
    G = K.game{ keep = { app = "pentago",
        get = function() if winner then return nil end if turn == 2 then return false end return { b = b, phase = phase } end,
        set = function(t) if type(t.b) ~= "table" or #t.b ~= 36 then return false end b, phase, turn, winner = t.b, t.phase or "place", 1, nil end },
        title = "Pentago", color = K.C.red, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = { row,
        { { text = "↶ Take back", callback = function() if turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Pentago", "On your turn place a white marble on any empty spot, then twist any one of the four 3×3 quadrants 90° clockwise (R) or anticlockwise (L). Get five in a row — across, down or diagonal — to win. The computer plays black.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pentago", is_doc_only = false }
