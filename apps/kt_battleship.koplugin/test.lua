-- Battleship rules check: fleets are placed legally and the computer's shooting always finishes a
-- game without shooting a square twice.   luajit apps/kt_battleship.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
local E = dofile(dir .. "/../../tools/lib/engine.lua")(dir .. "/app.lua", { "randomFleet", "fire", "aiShot", "sunkCount", "N", "FLEET" })
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end
math.randomseed(11)
local N = E.N

for g = 1, 500 do
    local ships, grid = E.randomFleet()
    local cells, ok = 0, #ships == #E.FLEET
    for s, sh in ipairs(ships) do
        ok = ok and #sh.cells == E.FLEET[s][2]
        local rs, cs = {}, {}
        for _, i in ipairs(sh.cells) do
            ok = ok and i >= 1 and i <= N * N and grid[i] == s
            rs[math.floor((i - 1) / N)] = true; cs[(i - 1) % N] = true
        end
        local nr, nc = 0, 0
        for _ in pairs(rs) do nr = nr + 1 end
        for _ in pairs(cs) do nc = nc + 1 end
        ok = ok and (nr == 1 or nc == 1) -- in a straight line
        cells = cells + #sh.cells
    end
    local used = 0
    for i = 1, N * N do if grid[i] ~= 0 then used = used + 1 end end
    ok = ok and used == cells -- no overlaps
    if not ok then check(false, "fleet " .. g .. " is legal") end
    checks = checks + 1
end

local total, worst = 0, 0
for g = 1, 300 do
    local ships, grid = E.randomFleet()
    local shots, sunkcell = {}, {}
    for i = 1, N * N do shots[i] = 0 end
    local n = 0
    while E.sunkCount(ships, shots) < #ships and n < N * N + 1 do
        local remaining = {}
        for _, sh in ipairs(ships) do
            local sunk = true
            for _, i in ipairs(sh.cells) do if shots[i] ~= 2 then sunk = false end end
            if not sunk then remaining[#remaining + 1] = sh.len end
        end
        local i = E.aiShot(shots, sunkcell, remaining)
        if not i or i < 1 or i > N * N or shots[i] ~= 0 then check(false, "game " .. g .. ": shot " .. tostring(i) .. " is new and on the board") break end
        local res, sh = E.fire(ships, grid, shots, i)
        if res == "sunk" then for _, c in ipairs(sh.cells) do sunkcell[c] = true end end
        n = n + 1
    end
    check(E.sunkCount(ships, shots) == #ships, "game " .. g .. ": the computer sinks the fleet")
    total = total + n
    if n > worst then worst = n end
end
print(string.format("computer needs %.1f shots on average (worst %d of %d squares)", total / 300, worst, N * N))
check(total / 300 < 65, "the computer shoots better than at random")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
