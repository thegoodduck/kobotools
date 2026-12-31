-- Scorpion rules: the deal (7 x 7, 3 face down in the first four columns, 3 in reserve), moves (any face-up
-- card with what is on it, onto one higher of the same suit; Kings to empty columns), the win, random play.
-- Run: luajit apps/kt_scorpion.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local BW, BH = 1012, 1098
local CW = math.floor(BW / 7) - 8
local CH = math.floor(CW * 1.4)
local DOWN, UP = math.floor(CW * 0.25), math.floor(CW * 0.45)
local function colX(i) return (i - 1) * (CW + 8) + CW / 2 end
local function cardY(cols, i, j)
    local y = 10
    for k = 1, j - 1 do y = y + (cols[i][k].up and UP or DOWN) end
    return y + 5
end
local function piles(s)
    local t = { r = s.reserve }
    for i = 1, 7 do t["c" .. i] = s.cols[i] end
    return t
end
local function count(s)
    local D = H.deck()
    for i = 1, 7 do D.list(s.cols[i]) end
    D.list(s.reserve)
    return D.ok(1)
end

for seed = 1, 20 do
    local A = H.open("scorpion", { seed = seed })
    local s = A.o.keep.get()
    local ok, down = #s.reserve == 3, 0
    for i = 1, 7 do
        if #s.cols[i] ~= 7 then ok = false end
        for j, x in ipairs(s.cols[i]) do
            if x.up == (i <= 4 and j <= 3) then ok = false end
            if not x.up then down = down + 1 end
        end
    end
    check(ok and down == 12, "seed " .. seed .. ": 7 columns of 7, 3 face down in columns 1-4, 3 in reserve")
    check(count(s), "seed " .. seed .. ": 52 different cards")
    -- the reserve goes onto the first three columns
    A.tap(BW - 30, BH - 30)
    s = A.o.keep.get()
    check(#s.reserve == 0 and #s.cols[1] == 8 and #s.cols[3] == 8 and #s.cols[4] == 7 and s.cols[2][8].up, "seed " .. seed .. ": the reserve deals one card each onto columns 1-3")
end

local function c(r, s, up) return { r = r, s = s, up = up ~= false } end
local function board(cols, reserve)
    local store = { ["scorpion/game.lua"] = { game = { cols = cols, reserve = reserve or {} } } }
    return H.open("scorpion", { seed = 1, store = store })
end
do
    local A = board({ { c(4, 2, false), c(7, 1), c(2, 3) }, { c(8, 1) }, {}, { c(8, 4) }, { c(13, 2) }, {}, {} })
    local s = A.o.keep.get()
    A.tap(colX(1), cardY(s.cols, 1, 2)); A.tap(colX(4), cardY(s.cols, 4, 1))
    s = A.o.keep.get()
    check(#s.cols[4] == 1 and #s.cols[1] == 3, "7♠ may not go on 8♣ (other suit)")
    A.tap(colX(1), cardY(s.cols, 1, 2)); A.tap(colX(2), cardY(s.cols, 2, 1))
    s = A.o.keep.get()
    check(#s.cols[2] == 3 and s.cols[2][3].r == 2 and #s.cols[1] == 1 and s.cols[1][1].up, "7♠ goes on 8♠ with the 2♦ on it; the 4♥ turns up")
    A.tap(colX(1), cardY(s.cols, 1, 1)); A.tap(colX(3), 30)
    s = A.o.keep.get()
    check(#s.cols[3] == 0, "only Kings go to empty columns")
    A.tap(colX(5), cardY(s.cols, 5, 1)); A.tap(colX(3), 30)
    s = A.o.keep.get()
    check(#s.cols[3] == 1 and #s.cols[5] == 0, "a King goes to an empty column")
end

-- the win: four columns K..A of one suit; counted once however often the board is tapped after
do
    local cols = { {}, {}, {}, {}, {}, {}, {} }
    for su = 1, 4 do for r = 13, 1, -1 do cols[su][#cols[su] + 1] = c(r, su) end end
    table.remove(cols[4]) -- A♣ waits on column 5
    cols[5] = { c(1, 4) }
    local A = board(cols)
    local before = A.setting("stats").won
    A.tap(colX(5), cardY(A.o.keep.get().cols, 5, 1)); A.tap(colX(4), 400)
    check((A.status or ""):find("won") ~= nil, "four suits K..A win: " .. tostring(A.status))
    for k = 1, 6 do A.tap(colX(k % 4 + 1), 30); A.tap(colX((k + 1) % 4 + 1), 600) end
    check(A.setting("stats").won == before + 1, "a win is counted once (counted " .. A.setting("stats").won - before .. " times)")
    -- Undo takes the win back, so winning the deal again (now or after reopening) still counts it once
    local function win(X) X.tap(colX(5), cardY(X.o.keep.get().cols, 5, 1)); X.tap(colX(4), 400) end
    A.press("Undo")
    check(A.setting("stats").won == before and #A.o.keep.get().cols[5] == 1, "Undo puts the A♣ back and takes the win back")
    check(not (A.status or ""):find("won Scorpion"), "after Undo the status no longer says won: " .. tostring(A.status))
    win(A)
    check(A.setting("stats").won == before + 1, "winning again after Undo counts the deal once (won " .. A.setting("stats").won - before .. " times)")
    A.press("Undo")
    local B = H.open("scorpion", { seed = 2, store = A.store })
    win(B)
    check(B.setting("stats").won == before + 1, "undo, reopen and win again: still counted once (won " .. B.setting("stats").won - before .. " times)")
end

do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("scorpion", { seed = 200 + seed })
        local prev = H.copy(A.o.keep.get())
        H.monkey(A, 1500, function(A, what)
            local s = A.o.keep.get()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            for i = 1, 7 do
                local seenUp = false
                for _, x in ipairs(s.cols[i]) do
                    if x.up then seenUp = true elseif seenUp then check(false, "face-down card above a face-up one"); return false end
                end
            end
            if prev and not what:find("press") then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    local legal
                    if m.from == "r" then legal = true
                    elseif m.below then legal = m.below.r == m.first.r + 1 and m.below.s == m.first.s
                    else legal = m.first.r == 13 end
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d/%d onto %s"):format(seed, what, m.first.r, m.first.s, m.below and (m.below.r .. "/" .. m.below.s) or "empty")) end
                end
            end
            prev = H.copy(s)
        end, { skip = { "Rules" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
