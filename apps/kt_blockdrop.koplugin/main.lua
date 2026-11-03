-- Block Drop: Turn-based falling blocks: every move drops the piece a step. Clear lines, levels speed up
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.blockdrop = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("blockdrop")
    local best = st:readSetting("best", 0)
    local COLS_, ROWS_ = 10, 18
    local SHAPES = {
        { { 0, 0 }, { 0, 1 }, { 0, 2 }, { 0, 3 } }, { { 0, 0 }, { 0, 1 }, { 1, 0 }, { 1, 1 } }, { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, 2 } },
        { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 1, 2 } }, { { 0, 2 }, { 1, 0 }, { 1, 1 }, { 1, 2 } }, { { 0, 0 }, { 0, 1 }, { 1, 1 }, { 1, 2 } }, { { 0, 1 }, { 0, 2 }, { 1, 0 }, { 1, 1 } },
    }
    local well, piece, nextP, score, lines, level, over, G
    local function newPiece()
        piece = { cells = K.copy(SHAPES[nextP]), r = 0, c = 3, col = nextP }
        nextP = math.random(#SHAPES)
    end
    local function fits(cells, r, c)
        for _, p in ipairs(cells) do
            local rr, cc = r + p[1], c + p[2]
            if cc < 0 or cc >= COLS_ or rr >= ROWS_ or (rr >= 0 and well[rr][cc]) then return false end
        end
        return true
    end
    local function setup()
        well = {}
        for r = 0, ROWS_ - 1 do well[r] = {} end
        score, lines, level, over = 0, 0, 1, false
        nextP = math.random(#SHAPES); newPiece()
    end
    local function lock()
        for _, p in ipairs(piece.cells) do
            local rr = piece.r + p[1]
            if rr < 0 then over = true else well[rr][piece.c + p[2]] = piece.col end
        end
        local cleared = 0
        for r = ROWS_ - 1, 0, -1 do
            local full = true
            for c = 0, COLS_ - 1 do if not well[r][c] then full = false break end end
            if full then
                for rr = r, 1, -1 do well[rr] = well[rr - 1] end
                well[0] = {}
                cleared = cleared + 1
                r = r + 1
            end
        end
        -- re-check rows after shifting
        local again = true
        while again do
            again = false
            for r = ROWS_ - 1, 0, -1 do
                local full = true
                for c = 0, COLS_ - 1 do if not well[r][c] then full = false break end end
                if full then for rr = r, 1, -1 do well[rr] = well[rr - 1] end well[0] = {}; cleared = cleared + 1; again = true; break end
            end
        end
        if cleared > 0 then lines = lines + cleared; score = score + ({ 100, 300, 500, 800 })[math.min(4, cleared)] * level; level = 1 + math.floor(lines / 8) end
        if score > best then best = score; st:saveSetting("best", best); st:flush() end
        newPiece()
        if not fits(piece.cells, piece.r, piece.c) then over = true end
    end
    local function gravity(steps)
        for _ = 1, steps do
            if fits(piece.cells, piece.r + 1, piece.c) then piece.r = piece.r + 1 else lock(); return end
        end
    end
    local function act(fn)
        if over then return end
        fn()
        if not over then gravity(level >= 5 and 2 or 1) end
        G.set(over and ("Game over! " .. score .. " points (best " .. best .. ")") or string.format("Score %d   Lines %d   Level %d   Best %d", score, lines, level, best))
        G.redraw(over)
    end
    local function paint(bb, x, y, w, h)
        local cs = math.floor(math.min((w - 220) / COLS_, h / ROWS_))
        local ox = x + 10
        K.fill(bb, ox, y, cs * COLS_, cs * ROWS_, K.rgb(0x20, 0x24, 0x40))
        for r = 0, ROWS_ - 1 do for c = 0, COLS_ - 1 do
            local v = well[r][c]
            if v then K.box(bb, ox + c * cs + 1, y + r * cs + 1, cs - 2, cs - 2, K.SEQ[v], K.BLACK, 2) end
        end end
        -- ghost
        local gr = piece.r
        while fits(piece.cells, gr + 1, piece.c) do gr = gr + 1 end
        for _, p in ipairs(piece.cells) do if gr + p[1] >= 0 then K.border(bb, ox + (piece.c + p[2]) * cs + 2, y + (gr + p[1]) * cs + 2, cs - 4, cs - 4, 2, K.GRAY) end end
        for _, p in ipairs(piece.cells) do if piece.r + p[1] >= 0 then K.box(bb, ox + (piece.c + p[2]) * cs + 1, y + (piece.r + p[1]) * cs + 1, cs - 2, cs - 2, K.SEQ[piece.col], K.WHITE, 2) end end
        local px = ox + cs * COLS_ + 30
        K.drawTextL(bb, "Next", 28, px, y + 10, K.BLACK, true)
        for _, p in ipairs(SHAPES[nextP]) do K.box(bb, px + p[2] * 40, y + 60 + p[1] * 40, 38, 38, K.SEQ[nextP], K.BLACK, 2) end
        K.drawTextL(bb, "Level " .. level, 28, px, y + 200, K.C.blue, true)
        K.drawTextL(bb, lines .. " lines", 26, px, y + 240, K.DARK)
    end
    local function rotate()
        local rc = {}
        for i, p in ipairs(piece.cells) do rc[i] = { p[2], 2 - p[1] } end
        for _, kick in ipairs({ 0, -1, 1, -2, 2 }) do if fits(rc, piece.r, piece.c + kick) then piece.cells = rc; piece.c = piece.c + kick; return end end
    end
    setup()
    G = K.game{ title = "Block Drop", color = K.C.purple, paint = paint, on_close = on_close,
        on_swipe = function(d) if d == "west" then act(function() if fits(piece.cells, piece.r, piece.c - 1) then piece.c = piece.c - 1 end end)
            elseif d == "east" then act(function() if fits(piece.cells, piece.r, piece.c + 1) then piece.c = piece.c + 1 end end)
            elseif d == "north" then act(rotate) else act(function() while fits(piece.cells, piece.r + 1, piece.c) do piece.r = piece.r + 1 end end) end end,
        rows = { { { text = "◀", callback = function() act(function() if fits(piece.cells, piece.r, piece.c - 1) then piece.c = piece.c - 1 end end) end },
            { text = "⟳", callback = function() act(rotate) end },
            { text = "▶", callback = function() act(function() if fits(piece.cells, piece.r, piece.c + 1) then piece.c = piece.c + 1 end end) end },
            { text = "▼", callback = function() act(function() end) end },
            { text = "Drop", bg = K.C.lpurple, callback = function() act(function() while fits(piece.cells, piece.r + 1, piece.c) do piece.r = piece.r + 1 end end) end } },
            { { text = "New game", callback = function() setup(); G.set("New game"); G.redraw(true) end },
              { text = "Help", callback = function() K.viewer("Block Drop", "A turn-based take on falling blocks, made for e-ink: nothing moves until you do. Every move (left, right, rotate, ▼) also drops the piece one row; from level 5 it drops two. Drop sends it straight down. Fill whole rows to clear them. Swipe works too: left/right, up = rotate, down = drop.") end } } } }
    G.set("Score 0   Best " .. best); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_blockdrop", is_doc_only = false }
