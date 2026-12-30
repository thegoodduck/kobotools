-- Nim rules: the AI's "optimal" move checked against brute-force game values for every
-- position of up to 4 heaps of 0..7 sticks, in normal play and in misere play.
-- Run: luajit apps/kt_nim.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_nim.koplugin/app.lua", { "MAXS", "xor", "optimalMove" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
check(E.xor(5, 3) == 6 and E.xor(7, 7) == 0 and E.xor(0, 4) == 4 and E.xor(6, 1) == 7, "xor")

-- brute force: win[key] = true if the player to move wins (normal: taking the last stick wins;
-- misere: taking the last stick loses)
local function solver(misere)
    local memo = {}
    local function key(h) local t = {} for i = 1, #h do t[i] = h[i] end table.sort(t) return table.concat(t, ",") end
    local function win(h)
        local k = key(h)
        if memo[k] ~= nil then return memo[k] end
        local total = 0
        for i = 1, #h do total = total + h[i] end
        local r
        if total == 0 then r = misere -- no move: in normal play you lost; in misere the opponent took the last stick
        else
            r = false
            for i = 1, #h do
                for t = 0, h[i] - 1 do
                    local old = h[i]; h[i] = t
                    local w = win(h)
                    h[i] = old
                    if not w then r = true break end
                end
                if r then break end
            end
        end
        memo[k] = r
        return r
    end
    return win
end
for _, misere in ipairs({ false, true }) do
    local win = solver(misere)
    local positions, wrong = 0, 0
    local function each(h, i, nh)
        if i > nh then
            local total = 0
            for k = 1, nh do total = total + h[k] end
            if total == 0 then return end
            positions = positions + 1
            local idx, to = E.optimalMove(h, misere)
            if not idx or not to or to >= h[idx] or to < 0 then wrong = wrong + 1 return end
            if win(h) then
                local old = h[idx]; h[idx] = to
                local w = win(h)
                h[idx] = old
                if w then
                    wrong = wrong + 1
                    if wrong <= 5 then print("  " .. (misere and "misere " or "normal ") .. table.concat(h, ",", 1, nh) .. ": AI moves heap " .. idx .. " to " .. to .. ", a losing move") end
                end
            end
            return
        end
        for v = 0, E.MAXS do h[i] = v; each(h, i + 1, nh) end
    end
    for nh = 1, 4 do each({}, 1, nh) end
    check(wrong == 0, string.format("%s: %d positions, the AI wins every won position (%d wrong)", misere and "misere" or "normal", positions, wrong))
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
