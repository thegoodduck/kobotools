-- Kuromasu saved puzzles: a puzzle kept mid-solve opens again as it was, and a damaged save (a cell or
-- clue that isn't a small whole number, a row that isn't a list, the wrong size) is turned down by the
-- restore, so the kit sets up a fresh puzzle that paints and plays without an error. A damaged level
-- setting starts over at level 1.
-- Run: luajit apps/kt_kuromasu.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check

-- the stand-in kit has no K.grid: give it ktkit's
local fakeK = H.fakeK
H.fakeK = function(store, A)
    local K = fakeK(store, A)
    rawset(K, "grid", function(w, h, R, C)
        local cell = math.floor(math.min(w / C, h / R))
        local ox, oy = math.floor((w - cell * C) / 2), math.floor((h - cell * R) / 2)
        return { cell = cell, ox = ox, oy = oy, R = R, C = C,
            xy = function(r, c) return ox + (c - 1) * cell, oy + (r - 1) * cell end,
            hit = function(x, y)
                local c, r = math.floor((x - ox) / cell) + 1, math.floor((y - oy) / cell) + 1
                if x < ox or y < oy or c < 1 or c > C or r < 1 or r > R then return nil end
                return r, c
            end }
    end)
    return K
end

local function reopen(store, seed)
    local A = H.open("kuromasu", { seed = seed or 7, store = store })
    local ok, e = pcall(function()
        A.paint()
        for k = 1, 40 do A.tap((k * 137) % A.bw, (k * 311) % A.bh); A.paint() end
        A.press("Undo"); A.press("Clear"); A.paint()
    end)
    return A, A.G.resumed == true, ok, e
end

for _, level in ipairs({ 1, 4, 9 }) do
    local A = H.open("kuromasu", { seed = level, store = { ["kuromasu/settings.lua"] = { level = level } } })
    for k = 1, 25 do A.tap((k * 173) % A.bw, (k * 251) % A.bh) end
    local base = H.plain(A.o.keep.get())
    check(type(base) == "table" and base.N >= 5, "level " .. level .. ": a puzzle in progress is kept")
    local function store(g) return { ["kuromasu/settings.lua"] = { level = level }, ["kuromasu/game.lua"] = { game = g } } end
    local B = H.open("kuromasu", { seed = 99, store = store(H.copy(base)) })
    check(B.G.resumed and H.same(H.plain(B.o.keep.get()), base), "level " .. level .. ": the kept puzzle opens again as it was")
    local _, resumed, ok, e = reopen(store(H.copy(base)))
    check(resumed and ok, "level " .. level .. ": the kept puzzle paints and plays: " .. tostring(e))
    local cr = 1
    while not next(base.clue[cr] or {}) do cr = cr + 1 end
    local cc = next(base.clue[cr])
    local cases = {
        { "a cell of 7", function(g) g.s[2][3] = 7 end },
        { "a cell that is text", function(g) g.s[1][1] = "x" end },
        { "a cell that is a boolean", function(g) g.s[3][2] = true end },
        { "a missing cell", function(g) g.s[2][g.N] = nil end },
        { "a row that is a number", function(g) g.s[4] = 3 end },
        { "a clue that is a boolean", function(g) g.clue[cr][cc] = true end },
        { "a clue that is a table", function(g) g.clue[cr][cc] = {} end },
        { "a clue of 0", function(g) g.clue[cr][cc] = 0 end },
        { "a clue row that is text", function(g) g.clue[cr] = "x" end },
        { "the wrong size", function(g) g.N = g.N + 1; g.s[g.N] = {} end },
    }
    for _, cs in ipairs(cases) do
        local g = H.copy(base)
        cs[2](g)
        local C, resumed2, ok2, e2 = reopen(store(g))
        check(not resumed2, "level " .. level .. ", " .. cs[1] .. ": the damaged save is not used")
        check(C.restoreError == nil, "level " .. level .. ", " .. cs[1] .. ": turned down without an error: " .. tostring(C.restoreError))
        check(ok2, "level " .. level .. ", " .. cs[1] .. ": the fresh puzzle paints and plays: " .. tostring(e2))
    end
end

-- a damaged level setting starts over at level 1
for _, bad in ipairs({ "x", true, {}, -3, 2.5 }) do
    local A, _, ok, e = reopen({ ["kuromasu/settings.lua"] = { level = bad } })
    check(ok and (A.status or ""):find("^Level 1 ") ~= nil, "level " .. tostring(bad) .. " reads as level 1: " .. tostring(A.status or e))
end
T.done()
