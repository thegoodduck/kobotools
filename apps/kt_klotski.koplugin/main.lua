-- Klotski: Classic sliding-block puzzles: get the big block to the exit. 6 famous layouts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.klotski = function(on_close)
    local K = require("ktkit")
    local st = K.settings("klotski")
    local lvl = st:readSetting("lvl", 1)
    -- blocks: {r, c, h, w}; block 1 is the 2x2 target. Board 5 rows x 4 cols, exit bottom middle.
    local LEVELS = {
        { "Forget-me-not", { { 1, 2, 2, 2 }, { 1, 1, 2, 1 }, { 1, 4, 2, 1 }, { 3, 1, 2, 1 }, { 3, 4, 2, 1 }, { 3, 2, 1, 2 }, { 4, 2, 1, 1 }, { 4, 3, 1, 1 }, { 5, 1, 1, 1 }, { 5, 4, 1, 1 } } },
        { "Easy start", { { 1, 2, 2, 2 }, { 1, 1, 1, 1 }, { 2, 1, 1, 1 }, { 1, 4, 2, 1 }, { 3, 2, 1, 2 }, { 4, 1, 1, 1 }, { 4, 4, 1, 1 } } },
        { "Line up", { { 1, 2, 2, 2 }, { 1, 1, 2, 1 }, { 1, 4, 2, 1 }, { 3, 1, 1, 1 }, { 3, 2, 1, 1 }, { 3, 3, 1, 1 }, { 3, 4, 1, 1 }, { 4, 2, 1, 2 } } },
        { "Pennant", { { 1, 1, 2, 2 }, { 1, 3, 1, 2 }, { 2, 3, 1, 2 }, { 3, 1, 2, 1 }, { 3, 2, 2, 1 }, { 4, 3, 1, 1 }, { 4, 4, 1, 1 }, { 5, 3, 1, 1 }, { 5, 4, 1, 1 } } },
        { "Ladder", { { 1, 2, 2, 2 }, { 1, 1, 1, 1 }, { 1, 4, 1, 1 }, { 2, 1, 2, 1 }, { 2, 4, 2, 1 }, { 3, 2, 1, 2 }, { 4, 2, 1, 2 }, { 5, 1, 1, 1 }, { 5, 4, 1, 1 } } },
        { "Classic (hard)", { { 1, 2, 2, 2 }, { 1, 1, 2, 1 }, { 1, 4, 2, 1 }, { 3, 1, 2, 1 }, { 3, 4, 2, 1 }, { 3, 2, 1, 2 }, { 4, 2, 1, 1 }, { 4, 3, 1, 1 }, { 5, 2, 1, 1 }, { 5, 3, 1, 1 } } },
    }
    local blocks, sel, moves, G
    local function setup() blocks = K.copy(LEVELS[lvl][2]); sel, moves = nil, 0 end
    local function occupied(except)
        local o = {}
        for i, b in ipairs(blocks) do if i ~= except then for r = b[1], b[1] + b[3] - 1 do for c = b[2], b[2] + b[4] - 1 do o[r * 10 + c] = i end end end end
        return o
    end
    local function canMove(i, dr, dc)
        local b = blocks[i]
        local o = occupied(i)
        for r = b[1] + dr, b[1] + dr + b[3] - 1 do for c = b[2] + dc, b[2] + dc + b[4] - 1 do
            if r < 1 or r > 5 or c < 1 or c > 4 or o[r * 10 + c] then return false end
        end end
        return true
    end
    local function won() return blocks[1][1] == 4 and blocks[1][2] == 2 end
    local function status() G.set(won() and ("Solved “" .. LEVELS[lvl][1] .. "” in " .. moves .. " moves!") or (lvl .. ". " .. LEVELS[lvl][1] .. "   moves " .. moves)) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h - 40, 5, 4)
        K.fill(bb, x + gr.ox - 10, y + gr.oy - 10, gr.cell * 4 + 20, gr.cell * 5 + 20, K.C.brown)
        K.fill(bb, x + gr.ox, y + gr.oy, gr.cell * 4, gr.cell * 5, K.C.lbrown)
        K.fill(bb, x + gr.ox + gr.cell, y + gr.oy + gr.cell * 5, gr.cell * 2, 12, K.C.green)
        for i, b in ipairs(blocks) do
            local ax, ay = gr.xy(b[1], b[2])
            K.rbox(bb, x + ax + 5, y + ay + 5, gr.cell * b[4] - 10, gr.cell * b[3] - 10, i == 1 and K.C.red or K.SEQ[(i % 8) + 2], sel == i and K.C.yellow or K.BLACK, sel == i and 8 or 3, 18)
        end
    end
    local function tap(tx, ty)
        if won() then return end
        local gr = K.grid(G.bw, G.bh - 40, 5, 4)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        local o = occupied(nil)
        if o[r * 10 + c] then sel = o[r * 10 + c]; G.redraw(); return end
        if not sel then return end
        local b = blocks[sel]
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            -- tapped empty cell adjacent to the block in this direction?
            local hit = false
            for rr = b[1] + d[1], b[1] + d[1] + b[3] - 1 do for cc = b[2] + d[2], b[2] + d[2] + b[4] - 1 do if rr == r and cc == c then hit = true end end end
            if hit and canMove(sel, d[1], d[2]) then
                b[1], b[2] = b[1] + d[1], b[2] + d[2]
                moves = moves + 1
                if won() then local s = st:readSetting("solved") or {}; s[lvl] = math.min(s[lvl] or 9999, moves); st:saveSetting("solved", s); st:flush() end
                status(); G.redraw(won()); return
            end
        end
    end
    setup()
    local U = K.undo(function() return { blocks = blocks, moves = moves } end, 300, function(t) blocks, moves = t.blocks, t.moves end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup) -- new level: fresh history
    G = K.game{ keep = { app = "klotski",
        get = function() if won() then return nil end return { lvl = lvl, blocks = blocks, moves = moves } end,
        set = function(t) if t.lvl ~= lvl or type(t.blocks) ~= "table" or #t.blocks == 0 then return false end blocks, moves, sel = t.blocks, t.moves or 0, nil end },
        title = "Klotski", color = K.C.brown, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "◀ Puzzle", callback = function() lvl = (lvl - 2) % #LEVELS + 1; st:saveSetting("lvl", lvl); st:flush(); setup(); status(); G.redraw(true) end },
          { text = "Puzzle ▶", callback = function() lvl = lvl % #LEVELS + 1; st:saveSetting("lvl", lvl); st:flush(); setup(); status(); G.redraw(true) end },
          { text = "Restart", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Klotski", "Slide the blocks (no lifting!) to move the big red block to the green exit at the bottom. Tap a block, then tap an empty square right next to it to slide it one step.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_klotski", is_doc_only = false }
