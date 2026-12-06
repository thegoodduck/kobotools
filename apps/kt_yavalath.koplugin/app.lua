-- Yavalath: four in a row wins, but three in a row loses, on a hexagon of 61 cells
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local Y = dofile(here .. "/rules.lua")
    local COL = { K.C.blue, K.C.red }
    local SQ3 = math.sqrt(3)
    local function geom(w, h)
        local size = math.min((w - 30) / (8 * SQ3 + 1.7), (h - 30) / (12 + 1.7 * 2 / SQ3 * 1.0 + 0.3))
        return size, w / 2, h / 2
    end
    local function pos(i, size, cx, cy)
        local c = Y.cells[i]
        return math.floor(cx + size * SQ3 * (c[1] + c[2] / 2) + 0.5), math.floor(cy + size * 1.5 * c[2] + 0.5)
    end
    D.run{
        app = "yavalath", title = "Yavalath", color = K.rgb(0x3E, 0x3A, 0x5E), on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.4, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 40,
        options = { { key = "hints", label = "Hints", choices = { "Show danger and must-block cells", "No hints" }, values = { "on", "off" }, default = 1 } },
        rules = "Yavalath was invented in 2007 by Cameron Browne's game-designing computer program, Ludi.\n\nTake turns putting a stone of your colour on any empty cell of the hexagon (Blue starts).\n\n• Make a row of FOUR (or more) of your stones, in any of the three directions: you win.\n• Make a row of exactly THREE (and not four at the same time): you lose!\n\nIf the board fills up with neither, it's a draw.\n\nThe trick is to force your opponent: if you have two cells that would each give you four, they can't block both. And sometimes the only way to block is to make three…\n\nWith hints on, a small red dot marks cells that would make three for you (you'd lose), and an orange ring marks a cell where the other player would make four (block it!).",
        new = function() return Y.new() end,
        moves = Y.moves, play = Y.play, over = Y.over, eval = Y.eval,
        status = function(s) return string.format("Move %d · %d cells free", s.ply + 1, #Y.cells - s.ply) end,
        result_text = function(s, r, ctx)
            if r == 0 then return "The board is full: a draw" end
            local how = s.kind == 4 and " (four in a row)" or " (the other made three)"
            if ctx.mode() == 3 then return (r == 1 and "Blue" or "Red") .. " wins" .. how end
            if ctx.human(r) then return "You win! ★" .. how end
            return s.kind == 3 and "You made three in a row: the computer wins" or "The computer made four in a row"
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local size, cx, cy = geom(w, h)
            cx, cy = x + cx, y + cy
            K.fill(bb, x, y, w, h, K.rgb(0xE6, 0xE0, 0xD2))
            local rad = math.floor(size * 0.8)
            local hints = ctx.opt.hints ~= "off" and not s.res and ctx.human(s.turn) and not ctx.thinking()
            local line = {}
            if s.res and s.line then for _, j in ipairs(Y.lineAt(s.b, s.line, s.b[s.line])) do line[j] = true end end
            local last = ui.last and not ui.last.pass and ui.last[1]
            for i = 1, #Y.cells do
                local px, py = pos(i, size, cx, cy)
                local v = s.b[i]
                if v == 0 then
                    K.circle(bb, px, py, rad, K.rgb(0x9A, 0x92, 0x84))
                    K.circle(bb, px, py, rad - 3, K.rgb(0xFA, 0xF6, 0xEC))
                    if hints then
                        if Y.makes(s.b, i, 3 - s.turn) == 4 then K.circle(bb, px, py, rad - 8, K.C.orange, 6) end
                        if Y.makes(s.b, i, s.turn) == 3 then K.circle(bb, px, py, math.floor(rad * 0.22), K.C.red) end
                    end
                else
                    if line[i] then K.circle(bb, px, py, rad + 6, s.kind == 4 and K.C.green or K.BLACK) end
                    if i == last then K.circle(bb, px, py, rad + 6, K.C.purple) end
                    D.stone(K, bb, px, py, rad - 2, COL[v])
                end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local size, cx, cy = geom(w, h)
            local best, bd
            for i = 1, #Y.cells do
                local px, py = pos(i, size, cx, cy)
                local d = (tx - px) ^ 2 + (ty - py) ^ 2
                if not bd or d < bd then best, bd = i, d end
            end
            if best and bd <= (size * 0.95) ^ 2 and s.b[best] == 0 then return { best } end
        end,
    }
end
