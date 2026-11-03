-- Chess Daily Puzzle: Today's chess puzzle from Chess.com drawn on a colour board: find the best move, then reveal
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chessdaily = function(on_close)
    local K = require("ktkit")
    local GL = { K = "♚", Q = "♛", R = "♜", B = "♝", N = "♞", P = "♟" }
    local pz, board, reveal, G
    local function parseFEN(fen)
        local b = {}
        local placement = fen:match("^(%S+)")
        local r = 1
        for row in placement:gmatch("[^/]+") do
            b[r] = {}
            local c = 1
            for ch in row:gmatch(".") do
                local n = tonumber(ch)
                if n then c = c + n else b[r][c] = ch; c = c + 1 end
            end
            r = r + 1
        end
        return b, fen:match("^%S+%s+(%a)") == "w"
    end
    local function load(random)
        K.work("Fetching puzzle…", function() return K.getJSON("https://api.chess.com/pub/puzzle" .. (random and "/random" or ""), { ["User-Agent"] = "kobotools/2.0 (KOReader app)" }) end, function(d)
            if not d or not d.fen then K.info("Could not reach Chess.com.") return end
            pz = d
            board = parseFEN(d.fen)
            reveal = false
            G.set((d.title or "Puzzle") .. " · " .. (select(2, parseFEN(d.fen)) and "White" or "Black") .. " to move"); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not board then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local cell = math.floor(math.min(w - 40, h - 220) / 8)
        local ox, oy = x + (w - cell * 8) / 2, y + 10
        for r = 1, 8 do for c = 1, 8 do
            local dark = (r + c) % 2 == 1
            K.fill(bb, ox + (c - 1) * cell, oy + (r - 1) * cell, cell, cell, dark and K.rgb(0x76, 0x96, 0x56) or K.rgb(0xEE, 0xEE, 0xD2))
            local p = board[r] and board[r][c]
            if p then
                local white = p:upper() == p
                local cx, cy = ox + (c - 1) * cell, oy + (r - 1) * cell
                K.drawText(bb, GL[p:upper()], math.floor(cell * 0.78), cx + 2, cy + 2, cell, cell, white and K.rgb(0x40, 0x40, 0x40) or K.rgb(0xC0, 0xC0, 0xC0))
                K.drawText(bb, GL[p:upper()], math.floor(cell * 0.78), cx, cy, cell, cell, white and K.WHITE or K.BLACK)
            end
        end end
        for i = 1, 8 do
            K.drawText(bb, string.char(96 + i), 18, ox + (i - 1) * cell, oy + 8 * cell + 2, cell, 24, K.DARK)
            K.drawText(bb, tostring(9 - i), 18, ox - 26, oy + (i - 1) * cell, 24, cell, K.DARK)
        end
        local ty = oy + 8 * cell + 40
        if reveal then
            local moves = (pz.pgn or ""):gsub("%[.-%]", ""):gsub("%s+", " "):gsub("%*", ""):gsub("^%s+", "")
            K.drawWrapped(bb, "Solution: " .. moves, 30, x + 30, ty, w - 60, K.C.navy, true)
        else
            K.drawText(bb, "Find the best move — then tap Reveal", 26, x, ty, w, 40, K.DARK)
        end
    end
    G = K.game{ title = "Chess Daily Puzzle", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Reveal", callback = function() reveal = not reveal; G.redraw() end },
          { text = "Today", callback = function() load(false) end },
          { text = "Random puzzle", callback = function() load(true) end },
          { text = "Open in Lite Web", callback = function() if pz and pz.url then K.web(pz.url) end end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chessdaily", is_doc_only = false }
