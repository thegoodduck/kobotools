-- Quarto: Give your opponent the piece they must place; four in a row sharing a trait wins. vs CPU
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.quarto = function(on_close)
    local K = require("ktkit")
    K.seed()
    local board, avail, given, turn, phase, G -- phase: "give" (choose piece for opponent) / "place"
    -- piece = 0..15 bits: 1 tall, 2 dark, 4 square, 8 hollow
    local function setup()
        board, avail = {}, {}
        for i = 0, 15 do avail[i + 1] = i end
        given, turn, phase = nil, 1, "give"
    end
    local LINES = {}
    for i = 0, 3 do LINES[#LINES + 1] = { i * 4 + 1, i * 4 + 2, i * 4 + 3, i * 4 + 4 }; LINES[#LINES + 1] = { i + 1, i + 5, i + 9, i + 13 } end
    LINES[#LINES + 1] = { 1, 6, 11, 16 }; LINES[#LINES + 1] = { 4, 7, 10, 13 }
    local function winning(b)
        for _, l in ipairs(LINES) do
            local p = { b[l[1]], b[l[2]], b[l[3]], b[l[4]] }
            if p[1] and p[2] and p[3] and p[4] then
                for bit = 0, 3 do
                    local m = 2 ^ bit
                    local ones = 0 for k = 1, 4 do if math.floor(p[k] / m) % 2 == 1 then ones = ones + 1 end end
                    if ones == 0 or ones == 4 then return true end
                end
            end
        end
        return false
    end
    local function drawPiece(bb, cx, cy, s, p)
        local tall = p % 2 == 1
        local dark = math.floor(p / 2) % 2 == 1
        local square = math.floor(p / 4) % 2 == 1
        local hollow = math.floor(p / 8) % 2 == 1
        local r = math.floor(s * (tall and 0.42 or 0.28))
        local col = dark and K.C.navy or K.C.orange
        if square then K.fill(bb, cx - r, cy - r, 2 * r, 2 * r, K.BLACK); K.fill(bb, cx - r + 3, cy - r + 3, 2 * r - 6, 2 * r - 6, col)
        else K.circle(bb, cx, cy, r, K.BLACK); K.circle(bb, cx, cy, r - 3, col) end
        if hollow then K.circle(bb, cx, cy, math.floor(r * 0.4), K.WHITE) end
    end
    local function status()
        if phase == "over" then return end
        if turn == 1 then G.set(phase == "give" and "Choose a piece to give the computer" or "Place the piece the computer gave you")
        else G.set("Computer thinking…") end
    end
    local function cpuTurn()
        -- place given piece: win if possible, else random safe spot
        local spots = {} for i = 1, 16 do if not board[i] then spots[#spots + 1] = i end end
        local placeAt
        for _, s in ipairs(spots) do board[s] = given; if winning(board) then placeAt = s end board[s] = nil; if placeAt then break end end
        placeAt = placeAt or spots[math.random(#spots)]
        board[placeAt] = given; given = nil
        if winning(board) then phase = "over"; G.set("Computer wins with a Quarto!"); G.redraw(true); return end
        -- give a piece that can't win immediately for the player
        local safe = {}
        for i, p in ipairs(avail) do
            local danger = false
            for s = 1, 16 do if not board[s] then board[s] = p; if winning(board) then danger = true end board[s] = nil end end
            if not danger then safe[#safe + 1] = i end
        end
        if #avail == 0 then phase = "over"; G.set("Draw!"); G.redraw(true); return end
        local idx = #safe > 0 and safe[math.random(#safe)] or math.random(#avail)
        given = table.remove(avail, idx)
        turn, phase = 1, "place"
        status(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local bs = math.floor(math.min(w, h * 0.62))
        local cs = math.floor(bs / 4)
        local ox = x + math.floor((w - bs) / 2)
        -- board: a rounded square (a round one left the corner holes hanging off its edge)
        local bx = math.max(x, ox - 8)
        K.rrect(bb, bx, y, math.min(x + w, ox + bs + 8) - bx, bs, K.C.wood, math.floor(cs * 0.35))
        for i = 1, 16 do
            local cx, cy = ox + ((i - 1) % 4) * cs + cs / 2, y + math.floor((i - 1) / 4) * cs + cs / 2
            K.ring(bb, cx, cy, cs * 0.45, K.C.brown, 3)
            if board[i] then drawPiece(bb, cx, cy, cs, board[i]) end
        end
        local py = y + bs + 30
        if given then K.drawTextL(bb, "Piece to place:", 30, x, py, K.BLACK, true); drawPiece(bb, x + 330, py + 20, 90, given) end
        local per = 8
        local ps = math.floor(w / per)
        for k, p in ipairs(avail) do
            local cx, cy = x + ((k - 1) % per) * ps + ps / 2, py + 120 + math.floor((k - 1) / per) * ps
            drawPiece(bb, cx, cy, ps * 0.9, p)
        end
    end
    local function tap(tx, ty)
        if turn ~= 1 or phase == "over" then return end
        local bs = math.floor(math.min(G.bw, G.bh * 0.62))
        local cs = math.floor(bs / 4)
        local ox = math.floor((G.bw - bs) / 2)
        if phase == "place" and ty < bs and tx >= ox and tx < ox + bs then
            local i = math.floor(ty / cs) * 4 + math.floor((tx - ox) / cs) + 1
            if board[i] then return end
            board[i] = given; given = nil
            if winning(board) then phase = "over"; G.set("Quarto! You win!"); G.redraw(true); return end
            if #avail == 0 then phase = "over"; G.set("Draw!"); G.redraw(true); return end
            phase = "give"; status(); G.redraw(); return
        end
        if phase == "give" then
            local py = bs + 30 + 120
            local ps = math.floor(G.bw / 8)
            local k = math.floor((ty - py + ps / 2) / ps) * 8 + math.floor(tx / ps) + 1
            if avail[k] then
                given = table.remove(avail, k)
                turn = 2; status(); G.redraw()
                require("ui/uimanager"):scheduleIn(1, cpuTurn)
            end
        end
    end
    setup()
    G = K.game{ keep = { app = "quarto",
        get = function() if phase == "over" then return nil end if turn ~= 1 then return false end local b = {} for i = 1, 16 do b[i] = board[i] or -1 end return { b = b, a = avail, g = given, p = phase } end,
        set = function(t) if type(t.b) ~= "table" or #t.b ~= 16 or type(t.a) ~= "table" or (t.p ~= "give" and t.p ~= "place") or (t.p == "place" and type(t.g) ~= "number") then return false end board = {} for i = 1, 16 do if t.b[i] >= 0 then board[i] = t.b[i] end end avail, given, phase, turn = t.a, t.g, t.p, 1 end },
        title = "Quarto", color = K.C.brown, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New game", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Quarto", "16 pieces differ in four traits: big/small, orange/navy, round/square, solid/hollow. You choose which piece your opponent must place. Get four in a row (row, column or diagonal) that share at least one trait to win. Start: give the computer a piece from the tray.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_quarto", is_doc_only = false }
