-- Forty Thieves rules: the deal (two decks: ten columns of four face up, 64 in the stock), building down in
-- suit, runs moving only as far as single moves through empty columns allow, one pass through the stock,
-- eight foundations, and random play with all 104 cards accounted for.
-- Run: luajit apps/kt_fortythieves.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local GAP, BW, BH = 8, 1012, 1098
local CW = math.floor((BW - GAP * 11) / 10)
local CH = math.floor(CW * 1.4)
local TY = 10 + CH + 24
local function colX(i) return GAP + (i - 1) * (CW + GAP) + 20 end
local function stepOf(n) local st = math.floor(CH * 0.34) if n > 1 then st = math.min(st, math.floor((BH - TY - CH - 6) / (n - 1))) end return st end
local function tapCard(A, s, i, k) A.tap(colX(i), TY + (k - 1) * stepOf(#s.cols[i]) + 5) end
local function piles(s)
    local t = { stock = s.stock, waste = s.waste }
    for i = 1, 10 do t["c" .. i] = s.cols[i] end
    for f = 1, 8 do t["f" .. f] = {} if s.found[f] then for r = 1, s.found[f].r do t["f" .. f][r] = { r = r, s = s.found[f].s } end end end
    return t
end
local function count(s)
    local D = H.deck()
    for _, p in pairs(piles(s)) do D.list(p) end
    return D.ok(2)
end

for seed = 1, 10 do
    local A = H.open("fortythieves", { seed = seed })
    A.press("New deal")
    local s = A.saved()
    local ok = #s.stock == 64 and #s.waste == 0
    for i = 1, 10 do if #s.cols[i] ~= 4 then ok = false end end
    check(ok and count(s), "seed " .. seed .. ": ten columns of 4, 64 in the stock, 104 cards (two of each)")
end

local function c(r, s) return { r = r, s = s } end
local function board(cols, stock)
    local t = {}
    for i = 1, 10 do t[i] = cols[i] or {} end
    local store = { ["fortythieves/settings.lua"] = { game = { cols = t, found = {}, stock = stock or {}, waste = {}, moves = 0 } } }
    return H.open("fortythieves", { seed = 1, store = store })
end
do
    -- a run of three with one empty column: only two cards may move at once
    local full = { c(5, 4) }
    local cols = { { c(9, 1), c(8, 1), c(7, 1) }, { c(10, 1) } }
    for i = 3, 9 do cols[i] = full end
    local A = board(cols)
    local s = A.saved()
    tapCard(A, s, 1, 1); tapCard(A, s, 2, 1)
    s = A.saved()
    check(#s.cols[2] == 1 and #s.cols[1] == 3, "three cards can't move with one empty column")
    check((A.status or ""):find("Too many") ~= nil, "the player is told why: " .. tostring(A.status))
    -- with two empty columns they may
    cols[9] = {}
    local B = board(cols)
    s = B.saved()
    tapCard(B, s, 1, 1); tapCard(B, s, 2, 1)
    s = B.saved()
    check(#s.cols[2] == 4 and #s.cols[1] == 0, "three cards move with two empty columns")
    -- other suit refused; any card to an empty column
    local C = board({ { c(7, 2) }, { c(8, 1) } })
    s = C.saved()
    tapCard(C, s, 1, 1); tapCard(C, s, 2, 1)
    check(#C.saved().cols[2] == 1, "7♥ may not go on 8♠")
    tapCard(C, s, 1, 1); C.tap(colX(3), TY + 5)
    check(#C.saved().cols[3] == 1, "any card goes to an empty column")
    -- one pass through the stock
    local D = board({ { c(7, 2) } }, { c(1, 1) })
    D.tap(colX(1), 20)
    check(#D.saved().stock == 0 and #D.saved().waste == 1, "the stock deals to the waste")
    D.tap(colX(1), 20)
    check((D.status or ""):find("one pass") ~= nil and #D.saved().waste == 1, "no second pass")
end

do
    local bad = 0
    local id = function(x) return x end
    for seed = 1, 30 do
        local A = H.open("fortythieves", { seed = 700 + seed })
        A.press("New deal")
        local prev = A.saved()
        H.monkey(A, 1500, function(A, what)
            local s = A.saved()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            if prev and prev ~= s and not what:find("press") then
                local empties = 0
                for i = 1, 10 do if #prev.cols[i] == 0 then empties = empties + 1 end end
                for _, m in ipairs(H.moved(function(st)
                    local t = { stock = st.stock, waste = st.waste }
                    for i = 1, 10 do t["c" .. i] = st.cols[i] end
                    return t
                end, prev, s, id)) do
                    local legal
                    if m.to == "waste" then legal = m.from == "stock" and m.n == 1
                    elseif m.below then legal = m.below.s == m.first.s and m.below.r == m.first.r + 1 and m.n <= 2 ^ empties
                    else legal = m.n <= 2 ^ math.max(0, empties - 1) end
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d cards from %d/%d"):format(seed, what, m.n, m.first.r, m.first.s)) end
                end
            end
            prev = s
        end, { skip = { "Stats" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
