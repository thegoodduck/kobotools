-- Yukon rules: the deal (1 + 6..11 cards, 21 face down), moves (any face-up card with what is on it,
-- onto one higher of the other colour; Kings to empty columns), foundations, the win count, random play.
-- Run: luajit apps/kt_yukon.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local function red(c) return c.s == 2 or c.s == 3 end
-- geometry of app.lua (board 1012 wide)
local CW = math.floor(1012 / 7) - 8
local CH = math.floor(CW * 1.4)
local DOWN, UP = math.floor(CW * 0.28), math.floor(CW * 0.5)
local function colX(i) return (i - 1) * (CW + 8) + CW / 2 end
-- y of card j in column i
local function cardY(cols, i, j)
    local y = CH + 30
    for k = 1, j - 1 do y = y + (cols[i][k].up and UP or DOWN) end
    return y + 5
end
local function piles(s)
    local t = {}
    for i = 1, 7 do t["c" .. i] = s.cols[i] end
    for su = 1, 4 do t["f" .. su] = {} for r = 1, s.found[su] do t["f" .. su][r] = { r = r, s = su } end end
    return t
end
local function count(s)
    local D = H.deck()
    for i = 1, 7 do D.list(s.cols[i]) end
    for su = 1, 4 do D.run(su, 1, s.found[su]) end
    return D.ok(1)
end

-- the deal
for seed = 1, 20 do
    local A = H.open("yukon", { seed = seed })
    local s = A.o.keep.get()
    local okShape, down = true, 0
    for i = 1, 7 do
        local want = i == 1 and 1 or i + 4
        if #s.cols[i] ~= want then okShape = false end
        for j, c in ipairs(s.cols[i]) do
            if c.up ~= (j >= i) then okShape = false end
            if not c.up then down = down + 1 end
        end
    end
    check(okShape and down == 21, "seed " .. seed .. ": columns of 1, 6..11 cards, column i has i-1 face down")
    check(count(s), "seed " .. seed .. ": 52 different cards")
end

-- moves on a set-up board
local function c(r, s, up) return { r = r, s = s, up = up ~= false } end
local function board(cols, found)
    local store = { ["yukon/game.lua"] = { game = { cols = cols, found = found or { 0, 0, 0, 0 } } } }
    return H.open("yukon", { seed = 1, store = store })
end
do
    -- column 1: 9♠ (down) 8♥ 3♣ ; column 2: 9♣ ; column 3: empty
    local A = board({ { c(9, 1, false), c(8, 2), c(3, 4) }, { c(9, 4) }, {}, { c(13, 2) }, { c(1, 1) }, { c(2, 3) }, { c(12, 3) } })
    local s = A.o.keep.get()
    A.tap(colX(1), cardY(s.cols, 1, 2)); A.tap(colX(2), cardY(s.cols, 2, 1))
    s = A.o.keep.get()
    check(#s.cols[2] == 3 and s.cols[2][2].r == 8 and s.cols[2][3].r == 3, "8♥ moves onto 9♣ with the 3♣ on top of it")
    check(#s.cols[1] == 1 and s.cols[1][1].up, "the 9♠ left behind turns face up")
    -- 9♠ onto empty column: refused (not a King)
    A.tap(colX(1), cardY(s.cols, 1, 1)); A.tap(colX(3), CH + 40)
    s = A.o.keep.get()
    check(#s.cols[3] == 0 and #s.cols[1] == 1, "a 9 may not go to an empty column")
    -- K♥ to the empty column
    A.tap(colX(4), cardY(s.cols, 4, 1)); A.tap(colX(3), CH + 40)
    s = A.o.keep.get()
    check(#s.cols[3] == 1 and s.cols[3][1].r == 13 and #s.cols[4] == 0, "a King goes to an empty column")
    -- Q♦ onto K♥: same colour, refused
    A.tap(colX(7), cardY(s.cols, 7, 1)); A.tap(colX(3), cardY(s.cols, 3, 1))
    s = A.o.keep.get()
    check(#s.cols[3] == 1 and #s.cols[7] == 1, "Q♦ may not go on K♥ (same colour)")
    -- A♠ home, then 2♦ refused (other suit)
    A.tap(colX(5), cardY(s.cols, 5, 1)); A.tap(colX(5), 20)
    s = A.o.keep.get()
    check(s.found[1] == 1 and #s.cols[5] == 0, "A♠ goes to the foundations")
    A.tap(colX(6), cardY(s.cols, 6, 1)); A.tap(colX(6), 20)
    s = A.o.keep.get()
    check(s.found[3] == 0 and #s.cols[6] == 1, "2♦ can't go home before A♦")
    -- a face-down card can't be picked
    local B = board({ { c(5, 1, false), c(4, 2) }, { c(6, 4) }, {}, {}, {}, {}, {} })
    s = B.o.keep.get()
    B.tap(colX(1), cardY(s.cols, 1, 1) - 2); B.tap(colX(2), cardY(s.cols, 2, 1))
    s = B.o.keep.get()
    check(#s.cols[2] == 1 and #s.cols[1] == 2, "a face-down card can't be moved")
end

-- winning counts once, however often the board is tapped afterwards
do
    local cols = { {}, {}, {}, {}, {}, {}, { c(13, 1) } }
    local A = board(cols, { 12, 13, 13, 13 })
    local before = A.setting("stats").won
    A.tap(colX(7), cardY(A.o.keep.get().cols, 7, 1)); A.tap(colX(7), 20)
    check(A.status:find("won") ~= nil, "the last King home wins: " .. tostring(A.status))
    for _ = 1, 5 do A.tap(colX(3), 20); A.tap(colX(3), 400) end
    A.press("Auto")
    check(A.setting("stats").won == before + 1, "a win is counted once (won " .. A.setting("stats").won - before .. " times)")
end

-- Undo after a win takes the win back, so winning the same deal again (now or after reopening) counts once
do
    local A = board({ {}, {}, {}, {}, {}, {}, { c(13, 1) } }, { 12, 13, 13, 13 })
    local before = A.setting("stats").won
    local function win(X) X.tap(colX(7), cardY(X.o.keep.get().cols, 7, 1)); X.tap(colX(7), 20) end
    win(A)
    check(A.setting("stats").won == before + 1, "the win is counted")
    A.press("Undo")
    check(A.setting("stats").won == before and A.o.keep.get().found[1] == 12, "Undo puts the King back and takes the win back")
    win(A)
    check(A.setting("stats").won == before + 1, "winning again after Undo counts the deal once (won " .. A.setting("stats").won - before .. " times)")
    A.press("Undo")
    local B = H.open("yukon", { seed = 2, store = A.store })
    win(B)
    check(B.setting("stats").won == before + 1, "undo, reopen and win again: still counted once (won " .. B.setting("stats").won - before .. " times)")
end

-- a picked card that "Auto → foundations" sends home is no longer picked (tapping on used to crash)
do
    local A = board({ { c(1, 1) }, { c(9, 4) }, {}, {}, {}, {}, {} })
    A.tap(colX(1), cardY(A.o.keep.get().cols, 1, 1))
    A.press("Auto")
    local ok, e = pcall(A.tap, colX(2), cardY(A.o.keep.get().cols, 2, 1))
    check(ok, "tap after Auto sent the picked card home: " .. tostring(e))
    check(A.o.keep.get().found[1] == 1, "Auto sent the A♠ home")
end

-- random play: only legal moves, no card lost or doubled
do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("yukon", { seed = 100 + seed })
        local prev = H.copy(A.o.keep.get())
        H.monkey(A, 1500, function(A, what)
            local s = A.o.keep.get()
            if not s then prev = nil return end -- won: nothing kept
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            -- face-down cards only ever sit under face-up ones
            for i = 1, 7 do
                local seenUp = false
                for _, x in ipairs(s.cols[i]) do
                    if x.up then seenUp = true elseif seenUp then check(false, "face-down card above a face-up one"); return false end
                end
                if #s.cols[i] > 0 and not s.cols[i][#s.cols[i]].up then check(false, "top card face down"); return false end
            end
            if prev and not what:find("press") then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    local legal
                    if m.to:sub(1, 1) == "f" then legal = m.n == 1
                    elseif m.below then legal = m.below.r == m.first.r + 1 and red(m.below) ~= red(m.first)
                    else legal = m.first.r == 13 end
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d/%d onto %s"):format(seed, what, m.first.r, m.first.s, m.below and (m.below.r .. "/" .. m.below.s) or "empty")) end
                end
            end
            -- long columns close up rather than run off the bottom of the board
            for _, d in ipairs(A.paint()) do
                if d[2] + d[4] > A.bh then check(false, "seed " .. seed .. ": a card drawn below the board") return false end
            end
            prev = H.copy(s)
        end, { skip = { "Rules" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
