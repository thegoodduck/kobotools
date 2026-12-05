-- Solo Chess: Solitaire chess puzzles: every move must capture until one piece is left. Levels add pieces
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.solochess = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("solochess")
    local level = st:readSetting("level", 1)
    local N = 4
    local GLYPH = { K = "♚", Q = "♛", R = "♜", B = "♝", N = "♞", P = "♟" }
    local COL = { K = K.C.purple, Q = K.C.red, R = K.C.blue, B = K.C.green, N = K.C.orange, P = K.C.brown }
    local board, start, sel, hist, G
    local function clear(a, b, r1, c1, r2, c2)
        local dr, dc = (r2 > r1 and 1 or (r2 < r1 and -1 or 0)), (c2 > c1 and 1 or (c2 < c1 and -1 or 0))
        local r, c = r1 + dr, c1 + dc
        while r ~= r2 or c ~= c2 do if a[r][c] then return false end r, c = r + dr, c + dc end
        return true
    end
    -- can piece p at (r1,c1) move to (r2,c2) on board b (ignoring what is on the target)?
    local function canMove(b, p, r1, c1, r2, c2)
        local dr, dc = r2 - r1, c2 - c1
        local ar, ac = math.abs(dr), math.abs(dc)
        if ar == 0 and ac == 0 then return false end
        if p == "K" then return ar <= 1 and ac <= 1 end
        if p == "N" then return (ar == 1 and ac == 2) or (ar == 2 and ac == 1) end
        if p == "P" then return dr == -1 and ac == 1 end -- white pawns capture upwards
        if p == "R" then return (ar == 0 or ac == 0) and clear(b, nil, r1, c1, r2, c2) end
        if p == "B" then return ar == ac and clear(b, nil, r1, c1, r2, c2) end
        if p == "Q" then return (ar == 0 or ac == 0 or ar == ac) and clear(b, nil, r1, c1, r2, c2) end
    end
    local function copyB(b) local n = {} for r = 1, N do n[r] = {} for c = 1, N do n[r][c] = b[r][c] end end return n end
    local function generate(pieces)
        local types = { "Q", "R", "R", "B", "B", "N", "N", "N", "P", "P", "K" }
        for _ = 1, 400 do
            local b = {}
            for r = 1, N do b[r] = {} end
            b[math.random(1, N)][math.random(1, N)] = types[math.random(#types)]
            local count, fails = 1, 0
            while count < pieces and fails < 200 do
                -- pick a piece and move it backwards to an empty square, leaving a captured piece behind
                local occ = {}
                for r = 1, N do for c = 1, N do if b[r][c] then occ[#occ + 1] = { r, c } end end end
                local o = occ[math.random(#occ)]
                local p = b[o[1]][o[2]]
                local opts = {}
                for r = 1, N do for c = 1, N do
                    if not b[r][c] and canMove(b, p, r, c, o[1], o[2]) then opts[#opts + 1] = { r, c } end
                end end
                if #opts > 0 then
                    local d = opts[math.random(#opts)]
                    b[d[1]][d[2]] = p
                    b[o[1]][o[2]] = types[math.random(#types)]
                    count = count + 1
                else fails = fails + 1 end
            end
            if count == pieces then return b end
        end
    end
    local function left() local n = 0 for r = 1, N do for c = 1, N do if board[r][c] then n = n + 1 end end end return n end
    local function anyMove()
        for r1 = 1, N do for c1 = 1, N do if board[r1][c1] then
            for r2 = 1, N do for c2 = 1, N do if board[r2][c2] and canMove(board, board[r1][c1], r1, c1, r2, c2) then return true end end end
        end end end
        return false
    end
    local function pieces() return math.min(10, 2 + level) end
    local function setup()
        start = generate(pieces()) or generate(3)
        board = copyB(start); sel = nil; hist = {}
    end
    local function status()
        local n = left()
        if n == 1 then G.set("Level " .. level .. " solved! ★ Next ▶ (" .. (pieces() + 1) .. " pieces)")
        elseif not anyMove() then G.set("Stuck with " .. n .. " pieces — Undo or Restart")
        else G.set("Level " .. level .. " · " .. n .. " pieces left · every move must capture") end
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local dark = (r + c) % 2 == 1
            local bg = dark and K.rgb(0x76, 0x96, 0x56) or K.rgb(0xEE, 0xEE, 0xD2)
            if sel and sel[1] == r and sel[2] == c then bg = K.C.yellow end
            K.fill(bb, ax, ay, gr.cell, gr.cell, bg)
            if sel and board[r][c] and not (sel[1] == r and sel[2] == c) and canMove(board, board[sel[1]][sel[2]], sel[1], sel[2], r, c) then
                K.ring(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.44, K.C.red, 6)
            end
            local p = board[r][c]
            if p then K.drawText(bb, GLYPH[p], math.floor(gr.cell * 0.7), ax, ay, gr.cell, gr.cell, COL[p]) end
        end end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 3, K.BLACK)
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if sel and board[r][c] and not (sel[1] == r and sel[2] == c) and canMove(board, board[sel[1]][sel[2]], sel[1], sel[2], r, c) then
            hist[#hist + 1] = copyB(board)
            board[r][c] = board[sel[1]][sel[2]]; board[sel[1]][sel[2]] = nil
            sel = nil
            if left() == 1 then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        elseif board[r][c] then sel = (sel and sel[1] == r and sel[2] == c) and nil or { r, c }
        else sel = nil end
        status(); G.redraw(left() == 1)
    end
    setup()
    G = K.game{ keep = { app = "solochess",
        get = function() if left() <= 1 then return nil end local function flat(b) local f = {} for r = 1, N do for c = 1, N do f[(r - 1) * N + c] = b[r][c] or "" end end return f end return { b = flat(board), s = flat(start), lv = level } end,
        set = function(t) if t.lv ~= level or type(t.b) ~= "table" or #t.b ~= N * N or type(t.s) ~= "table" or #t.s ~= N * N then return false end local function grid(f) local b = {} for r = 1, N do b[r] = {} for c = 1, N do local p = f[(r - 1) * N + c] if p ~= "" then if not GLYPH[p] then error("bad piece") end b[r][c] = p end end end return b end board, start, sel, hist = grid(t.b), grid(t.s), nil, {} end },
        title = "Solo Chess", color = K.C.green, paint = paint, tap = tap, square = true, on_close = on_close, rows = {
        { { text = "Undo", callback = function() if #hist > 0 then board = table.remove(hist); sel = nil; status(); G.redraw() end end },
          { text = "Restart", callback = function() board = copyB(start); hist = {}; sel = nil; status(); G.redraw() end },
          { text = "Next ▶", callback = function() if left() == 1 then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Solo Chess", "All pieces are on your side. Every move must capture another piece, using normal chess moves (pawns capture diagonally upwards).\n\nKeep capturing until only one piece is left. Tap a piece, then tap a piece it can take (red rings show the options).\n\nEach level adds one more piece; every puzzle is generated so it can be solved.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_solochess", is_doc_only = false }
