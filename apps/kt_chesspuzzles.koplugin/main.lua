-- Knight & Queens: Knight's Tour and N-Queens chessboard puzzles
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chesspuzzles = function(on_close)
    local K = require("ktkit")
    local st = K.settings("chesspuzzles")
    local mode = st:readSetting("mode", "knight")
    local N = 8
    local visited, path, queens, G
    local KM = { { 1, 2 }, { 2, 1 }, { -1, 2 }, { -2, 1 }, { 1, -2 }, { 2, -1 }, { -1, -2 }, { -2, -1 } }
    local function reset() visited, path, queens = {}, {}, {} end
    local function attacked(r, c)
        for _, q in ipairs(queens) do if q[1] == r or q[2] == c or math.abs(q[1] - r) == math.abs(q[2] - c) then return true end end
        return false
    end
    local function knightMoves(r, c)
        local t = {}
        for _, m in ipairs(KM) do local rr, cc = r + m[1], c + m[2]; if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not visited[rr * 10 + cc] then t[#t + 1] = { rr, cc } end end
        return t
    end
    local function status()
        if mode == "knight" then
            local cur = path[#path]
            local opts = cur and #knightMoves(cur[1], cur[2]) or 64
            if #path == 64 then G.set("Complete tour! 64/64")
            elseif cur and opts == 0 then G.set("Stuck at " .. #path .. "/64. Undo or restart")
            else G.set("Knight's Tour: " .. #path .. "/64 — visit every square once") end
        else
            G.set(#queens == N and "Solved! 8 queens, none attacking" or ("Place 8 queens: " .. #queens .. "/8 placed"))
        end
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local cur = path[#path]
        local moves = {}
        if mode == "knight" and cur then for _, m in ipairs(knightMoves(cur[1], cur[2])) do moves[m[1] * 10 + m[2]] = true end end
        for r = 1, N do for c = 1, N do
            local cx, cy = gr.xy(r, c)
            cx, cy = x + cx, y + cy
            local dark = (r + c) % 2 == 1
            local col = dark and K.C.wood or K.C.lbrown
            if mode == "queens" and #queens > 0 and attacked(r, c) then col = dark and K.C.pink or K.C.lpink end
            K.fill(bb, cx, cy, gr.cell, gr.cell, col)
            if moves[r * 10 + c] then K.ring(bb, cx + gr.cell / 2, cy + gr.cell / 2, math.floor(gr.cell * 0.3), K.C.green, 6) end
            local v = visited[r * 10 + c]
            if v then
                if cur and cur[1] == r and cur[2] == c then K.drawText(bb, "♞", math.floor(gr.cell * 0.8), cx, cy, gr.cell, gr.cell, K.BLACK, true)
                else K.drawText(bb, v, math.floor(gr.cell * 0.4), cx, cy, gr.cell, gr.cell, K.C.navy, true) end
            end
        end end
        for _, q in ipairs(queens) do local cx, cy = gr.xy(q[1], q[2]); K.drawText(bb, "♛", math.floor(gr.cell * 0.8), x + cx, y + cy, gr.cell, gr.cell, K.C.purple, true) end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 4, K.BLACK)
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if mode == "knight" then
            local cur = path[#path]
            if cur then
                local ok = false
                for _, m in ipairs(knightMoves(cur[1], cur[2])) do if m[1] == r and m[2] == c then ok = true end end
                if not ok then return end
            end
            path[#path + 1] = { r, c }; visited[r * 10 + c] = #path
        else
            for i, q in ipairs(queens) do if q[1] == r and q[2] == c then table.remove(queens, i); status(); G.redraw(); return end end
            if attacked(r, c) then G.set("That square is attacked"); return end
            queens[#queens + 1] = { r, c }
        end
        status(); G.redraw()
    end
    reset()
    G = K.game{ keep = { app = "chesspuzzles",
        get = function() if (mode == "knight" and #path == 64) or (mode ~= "knight" and #queens == N) or (#path == 0 and #queens == 0) then return nil end return { m = mode, v = visited, p = path, q = queens } end,
        set = function(t) if t.m ~= mode or type(t.v) ~= "table" or type(t.p) ~= "table" or type(t.q) ~= "table" then return false end visited, path, queens = t.v, t.p, t.q end },
        title = "Knight & Queens", color = K.C.brown, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Knight's Tour", callback = function() mode = "knight"; st:saveSetting("mode", mode); st:flush(); reset(); status(); G.redraw(true) end },
          { text = "8 Queens", callback = function() mode = "queens"; st:saveSetting("mode", mode); st:flush(); reset(); status(); G.redraw(true) end },
          { text = "Undo", callback = function()
            if mode == "knight" then local p = table.remove(path); if p then visited[p[1] * 10 + p[2]] = nil end else table.remove(queens) end
            status(); G.redraw() end },
          { text = "Hint", callback = function()
            if mode ~= "knight" or not path[#path] then return end
            local cur = path[#path]
            local best, bn
            for _, m in ipairs(knightMoves(cur[1], cur[2])) do
                visited[m[1] * 10 + m[2]] = true
                local n = #knightMoves(m[1], m[2])
                visited[m[1] * 10 + m[2]] = nil
                if not bn or n < bn then best, bn = m, n end
            end
            if best then G.set("Warnsdorff hint: row " .. best[1] .. ", column " .. string.char(96 + best[2])) end end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chesspuzzles", is_doc_only = false }
