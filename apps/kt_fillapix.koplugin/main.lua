-- Fill-a-Pix: Picture logic with number clues: each number counts the filled squares around it. Levels grow
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fillapix = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("fillapix")
    local level = st:readSetting("level", 1)
    local N, pic, clue, s, G, won, tint
    local function setup()
        N = math.min(12, 5 + math.floor((level - 1) / 2))
        tint = K.SEQ[(level - 1) % #K.SEQ + 1]
        pic, clue, s = {}, {}, {}
        won = false
        -- smooth random blobs so the result looks like a picture
        for _try = 1, 60 do
        for r = 1, N do pic[r] = {} for c = 1, N do pic[r][c] = math.random() < 0.58 end end
        for _ = 1, 2 do
            local nx = {}
            for r = 1, N do nx[r] = {} for c = 1, N do
                local k = 0
                for dr = -1, 1 do for dc = -1, 1 do local rr, cc = r + dr, c + dc; if rr >= 1 and rr <= N and cc >= 1 and cc <= N and pic[rr][cc] then k = k + 1 end end end
                nx[r][c] = k >= 5 or (k == 4 and pic[r][c])
            end end
            pic = nx
        end
        local filled = 0
        for r = 1, N do for c = 1, N do if pic[r][c] then filled = filled + 1 end end end
        if filled >= N * N * 0.35 and filled <= N * N * 0.65 then break end
        end
        for r = 1, N do clue[r], s[r] = {}, {} for c = 1, N do
            local k = 0
            for dr = -1, 1 do for dc = -1, 1 do local rr, cc = r + dr, c + dc; if rr >= 1 and rr <= N and cc >= 1 and cc <= N and pic[rr][cc] then k = k + 1 end end end
            clue[r][c] = k; s[r][c] = 0
        end end
        -- hide some clues on later levels (any picture that fits the shown clues counts)
        local hide = math.min(0.45, (level - 1) * 0.04)
        for r = 1, N do for c = 1, N do if math.random() < hide then clue[r][c] = -1 end end end
    end
    local function clueState(r, c)
        local f, u = 0, 0
        for dr = -1, 1 do for dc = -1, 1 do local rr, cc = r + dr, c + dc
            if rr >= 1 and rr <= N and cc >= 1 and cc <= N then if s[rr][cc] == 1 then f = f + 1 elseif s[rr][cc] == 0 then u = u + 1 end end
        end end
        if f > clue[r][c] or f + u < clue[r][c] then return "bad" end
        if f == clue[r][c] and u == 0 then return "done" end
        if f == clue[r][c] then return "full" end
        return "open"
    end
    local function check()
        for r = 1, N do for c = 1, N do if clue[r][c] >= 0 then
            local f = 0
            for dr = -1, 1 do for dc = -1, 1 do local rr, cc = r + dr, c + dc; if rr >= 1 and rr <= N and cc >= 1 and cc <= N and s[rr][cc] == 1 then f = f + 1 end end end
            if f ~= clue[r][c] then return false end
        end end end
        return true
    end
    local function status() G.set(won and ("Level " .. level .. " complete! ★ Next ▶") or ("Level " .. level .. " · " .. N .. "×" .. N .. " · tap: fill → dot (empty) → clear")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local v = s[r][c]
            local bg = v == 1 and (won and tint or K.DARK) or K.WHITE
            K.box(bb, ax, ay, gr.cell, gr.cell, bg, K.GRAY, 1)
            if v == 2 then K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, math.max(3, gr.cell * 0.08), K.GRAY) end
            if clue[r][c] >= 0 and not won then
                local cs = clueState(r, c)
                local col = cs == "bad" and K.C.red or (cs == "done" and K.C.green or (cs == "full" and K.C.blue or (v == 1 and K.WHITE or K.BLACK)))
                if v == 1 and cs ~= "bad" then col = cs == "done" and K.C.lgreen or K.WHITE end
                K.drawText(bb, clue[r][c], math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, col, true)
            end
        end end
        -- thicker line every 5 cells
        for i = 0, N, 5 do
            local ax, ay = gr.xy(1, i + 1)
            K.fill(bb, x + ax - 1, y + gr.oy, 3, gr.cell * N, K.BLACK)
            ax, ay = gr.xy(i + 1, 1)
            K.fill(bb, x + gr.ox, y + ay - 1, gr.cell * N, 3, K.BLACK)
        end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 3, K.BLACK)
    end
    local function tap(tx, ty)
        if won then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        s[r][c] = (s[r][c] + 1) % 3
        if check() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup()
    local U = K.undo(function() return { s } end)
    G = K.game{ keep = { app = "fillapix",
        get = function() if won then return nil end return { level = level, N = N, pic = pic, clue = clue, s = s } end,
        set = function(t) if t.level ~= level or type(t.s) ~= "table" or type(t.clue) ~= "table" or #t.s ~= t.N then return false end N, pic, clue, s, won = t.N, t.pic, t.clue, t.s, false; tint = K.SEQ[(level - 1) % #K.SEQ + 1]; for r = 1, N do clue[r] = clue[r] or {}; pic[r] = pic[r] or {} end end },
        title = "Fill-a-Pix", color = K.C.purple, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do s[r][c] = 0 end end won = false; status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if won then G.set("Solved! Tap Next for a new puzzle"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Fill-a-Pix", "Each number tells how many squares are filled in the 3×3 block around it, including its own square.\n\nTap a square to fill it, tap again to mark it empty with a dot, and again to clear.\n\nClue colours: blue = enough filled (the rest must be empty), green = finished, red = impossible.\n\nWhen every clue fits, the hidden picture appears in colour. Grids grow every 2 levels and later levels hide some clues.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fillapix", is_doc_only = false }
