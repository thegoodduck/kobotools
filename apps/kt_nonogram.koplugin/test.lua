-- Nonogram rules: clues match the pictures, and every puzzle has exactly one solution
-- (counted by a line solver with backtracking), so it can be solved by reasoning, not guessing.
-- Run: luajit apps/kt_nonogram.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("tools/lib/engine.lua")("apps/kt_nonogram.koplugin/app.lua", { "PUZZLES", "runs" })
-- line solver: all placements of clue in a line consistent with known cells (0 unknown, 1 filled, 2 empty)
local function lineSolve(clue, line, n)
    if #clue == 1 and clue[1] == 0 then clue = {} end
    local canF, canE = {}, {}
    local any = false
    local cur = {}
    local function rec(ci, pos)
        if ci > #clue then
            for i = pos, n do if line[i] == 1 then return end end
            for i = 1, n do
                local v = (cur[i] == 1) and 1 or 2
                if i >= pos then v = 2 end
                if v == 1 then canF[i] = true else canE[i] = true end
            end
            any = true
            return
        end
        local len = clue[ci]
        local rest = 0
        for k = ci + 1, #clue do rest = rest + clue[k] + 1 end
        for start = pos, n - len - rest + 1 do
            local ok = true
            for i = pos, start - 1 do if line[i] == 1 then ok = false break end end
            if not ok then break end
            for i = start, start + len - 1 do if line[i] == 2 then ok = false break end end
            if ok and start + len <= n and line[start + len] == 1 then ok = false end
            if ok then
                for i = pos, start - 1 do cur[i] = 2 end
                for i = start, start + len - 1 do cur[i] = 1 end
                if start + len <= n then cur[start + len] = 2 end
                rec(ci + 1, start + len + 1)
            end
        end
    end
    rec(1, 1)
    if not any then return nil end
    local out = {}
    for i = 1, n do
        if canF[i] and not canE[i] then out[i] = 1 elseif canE[i] and not canF[i] then out[i] = 2 else out[i] = 0 end
    end
    return out
end
local function propagate(p, g)
    local n = p.n
    local changed = true
    while changed do
        changed = false
        for y = 1, n do
            local line = {}
            for x = 1, n do line[x] = g[(y - 1) * n + x] end
            local r = lineSolve(p.rc[y], line, n)
            if not r then return false end
            for x = 1, n do if line[x] == 0 and r[x] ~= 0 then g[(y - 1) * n + x] = r[x]; changed = true end end
        end
        for x = 1, n do
            local line = {}
            for y = 1, n do line[y] = g[(y - 1) * n + x] end
            local r = lineSolve(p.cc[x], line, n)
            if not r then return false end
            for y = 1, n do if line[y] == 0 and r[y] ~= 0 then g[(y - 1) * n + x] = r[y]; changed = true end end
        end
    end
    return true
end
local function count(p, g, cap)
    if not propagate(p, g) then return 0 end
    for i = 1, p.n * p.n do
        if g[i] == 0 then
            local total = 0
            for _, v in ipairs({ 1, 2 }) do
                local h = {}
                for k = 1, #g do h[k] = g[k] end
                h[i] = v
                total = total + count(p, h, cap - total)
                if total >= cap then return total end
            end
            return total
        end
    end
    return 1
end

check(#E.PUZZLES == 30, "30 puzzles")
-- clues: runs of the picture; an empty line has the clue {0}
do
    local r = E.runs(nil, 10, function(i) return ("##.###...#"):sub(i, i) == "#" and 1 or 0 end)
    check(table.concat(r, ",") == "2,3,1", "runs of ##.###...# are 2,3,1")
    local z = E.runs(nil, 5, function() return 0 end)
    check(#z == 1 and z[1] == 0, "an empty line has the clue 0")
end
for i, p in ipairs(E.PUZZLES) do
    local rows = p[2]
    local okShape = #rows == p.n and (p.n == 5 or p.n == 10)
    for _, r in ipairs(rows) do if #r ~= p.n or r:find("[^#.]") then okShape = false end end
    check(okShape, p[1] .. ": square grid of # and .")
    local g = {}
    for k = 1, p.n * p.n do g[k] = 0 end
    local sols = count(p, g, 2)
    check(sols == 1, p[1] .. ": exactly one solution (found " .. sols .. (sols >= 2 and "+" or "") .. ")")
    -- the picture itself satisfies its clues
    local h = {}
    for y = 1, p.n do for x = 1, p.n do h[(y - 1) * p.n + x] = rows[y]:sub(x, x) == "#" and 1 or 2 end end
    check(propagate(p, h), p[1] .. ": the picture satisfies its own clues")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
