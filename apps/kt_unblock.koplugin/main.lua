-- Unblock: Rush-hour style sliding puzzle: free the red car. Generated levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.unblock = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("unblock")
    local level = st:readSetting("level", 1)
    local N = 6
    local cars, sel, moves, G -- car: {r, c, len, horiz, col}
    local function occ(except)
        local o = {}
        for i, cr in ipairs(cars) do
            if i ~= except then
                for k = 0, cr.len - 1 do
                    local r, c = cr.r + (cr.h and 0 or k), cr.c + (cr.h and k or 0)
                    o[r * 10 + c] = i
                end
            end
        end
        return o
    end
    local function canMove(i, d)
        local cr = cars[i]
        local o = occ(i)
        local r, c = cr.r + (cr.h and 0 or d), cr.c + (cr.h and d or 0)
        for k = 0, cr.len - 1 do
            local rr, cc = r + (cr.h and 0 or k), c + (cr.h and k or 0)
            if rr < 1 or rr > N or cc < 1 or cc > N or o[rr * 10 + cc] then return false end
        end
        return true
    end
    local function key() local t = {} for i, cr in ipairs(cars) do t[i] = cr.r .. "," .. cr.c end return table.concat(t, ";") end
    local function setup()
        -- place cars randomly with the red car on row 3, then scramble by random legal moves backwards from a solvable state
        for _ = 1, 200 do
            cars = { { r = 3, c = 5, len = 2, h = true, col = 1 } }
            local n = math.min(13, 6 + level)
            for _ = 1, 200 do
                if #cars >= n then break end
                local h = math.random(2) == 1
                local len = math.random(10) <= 7 and 2 or 3
                local r, c = math.random(N), math.random(N)
                if not (h and r == 3) then
                    local cand = { r = r, c = c, len = len, h = h, col = (#cars % (#K.SEQ - 1)) + 2 }
                    cars[#cars + 1] = cand
                    local ok = true
                    local o = occ(#cars)
                    for k = 0, len - 1 do
                        local rr, cc = r + (h and 0 or k), c + (h and k or 0)
                        if rr > N or cc > N or o[rr * 10 + cc] then ok = false end
                    end
                    if not ok then table.remove(cars) end
                end
            end
            -- random walk to scramble
            for _ = 1, 300 + level * 60 do
                local i = math.random(#cars)
                local d = math.random(2) == 1 and 1 or -1
                if canMove(i, d) then local cr = cars[i]; if cr.h then cr.c = cr.c + d else cr.r = cr.r + d end end
            end
            -- require that the red car is blocked
            local o = occ(1)
            local blocked = false
            for c = cars[1].c + 2, N do if o[30 + c] then blocked = true end end
            if blocked then break end
        end
        sel, moves = nil, 0
    end
    local function won() return cars[1].c + cars[1].len - 1 == N end
    local function status() G.set(won() and ("Free! Level " .. level .. " in " .. moves .. " moves → Next") or ("Level " .. level .. "   moves " .. moves .. "   tap a car, then where to slide it")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w - 60, h, N, N) -- room on the right for the exit arrow
        K.fill(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, K.GRAY_E)
        for r = 1, N do for c = 1, N do local ax, ay = gr.xy(r, c); K.border(bb, x + ax, y + ay, gr.cell, gr.cell, 1, K.LIGHT) end end
        -- walls all round, with the exit (row 3, right side) as a green gap with an arrow
        local bx, by, bs = x + gr.ox, y + gr.oy, gr.cell * N
        K.fill(bb, bx, by, bs, 8, K.DARK); K.fill(bb, bx, by + bs - 8, bs, 8, K.DARK)
        K.fill(bb, bx, by, 8, bs, K.DARK); K.fill(bb, bx + bs - 8, by, 8, bs, K.DARK)
        local ex, ey = gr.xy(3, N)
        local gx = bx + bs - 8
        K.fill(bb, gx, y + ey + 6, 8, gr.cell - 12, K.GRAY_E)                 -- the gap in the wall
        local ay = y + ey + gr.cell / 2
        K.fill(bb, gx + 8, ay - 12, 22, 24, K.C.green)                       -- arrow shaft + head
        K.poly(bb, { gx + 28, ay - 30, gx + 56, ay, gx + 28, ay + 30 }, K.C.green)
        for i, cr in ipairs(cars) do
            local ax, ay = gr.xy(cr.r, cr.c)
            local ww = cr.h and gr.cell * cr.len or gr.cell
            local hh = cr.h and gr.cell or gr.cell * cr.len
            K.rbox(bb, x + ax + 6, y + ay + 6, ww - 12, hh - 12, i == 1 and K.C.red or K.SEQ[cr.col], sel == i and K.C.yellow or K.BLACK, sel == i and 8 or 3, 16)
        end
    end
    local function tap(tx, ty)
        if won() then return end
        local gr = K.grid(G.bw - 60, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        local o = occ(nil)
        if o[r * 10 + c] then sel = o[r * 10 + c]; G.redraw(); return end
        if not sel then return end
        local cr = cars[sel]
        local d
        if cr.h and r == cr.r then d = c < cr.c and -1 or 1 elseif not cr.h and c == cr.c then d = r < cr.r and -1 or 1 end
        if not d then return end
        local target = cr.h and c or r
        local moved = false
        while true do
            local front = cr.h and (d > 0 and cr.c + cr.len - 1 or cr.c) or (d > 0 and cr.r + cr.len - 1 or cr.r)
            if (d > 0 and front >= target) or (d < 0 and front <= target) then break end
            if not canMove(sel, d) then break end
            if cr.h then cr.c = cr.c + d else cr.r = cr.r + d end
            moved = true
        end
        if moved then moves = moves + 1 end
        if won() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won())
    end
    setup()
    local U = K.undo(function() return { cars = cars, moves = moves } end, 300, function(t) cars, moves = t.cars, t.moves end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup) -- new level: fresh history
    G = K.game{ keep = { app = "unblock",
        get = function() if won() then return nil end return { level = level, cars = cars, moves = moves } end,
        set = function(t) if t.level ~= level or type(t.cars) ~= "table" or #t.cars == 0 then return false end cars, moves, sel = t.cars, t.moves or 0, nil end },
        title = "Unblock", color = K.C.red, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Next ▶", callback = function() if won() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "New puzzle", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Unblock", "Slide the cars along their direction to clear a path, then drive the red car out through the green exit on the right. Tap a car to select it, then tap an empty square in its row/column to slide it there.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_unblock", is_doc_only = false }
