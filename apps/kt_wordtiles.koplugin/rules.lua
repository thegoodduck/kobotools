-- Word Tiles: a crossword tile game for two on a 13×13 board (its own board, tiles and values).
-- board[r][c] = { ch = "a".."z", blank = true/nil } or nil. A rack is a list of "a".."z" or "?" (blank).
local bit = require("bit")
local R = {}
R.N = 13
R.CENTER = 7
R.RACK = 7
R.BINGO = 35
R.VALUE = { a = 1, b = 3, c = 3, d = 2, e = 1, f = 4, g = 2, h = 4, i = 1, j = 8, k = 5, l = 1, m = 3, n = 1, o = 1,
    p = 3, q = 10, r = 1, s = 1, t = 1, u = 2, v = 5, w = 4, x = 8, y = 4, z = 10, ["?"] = 0 }
R.COUNT = { a = 8, b = 2, c = 2, d = 4, e = 11, f = 2, g = 3, h = 2, i = 7, j = 1, k = 1, l = 4, m = 2, n = 5, o = 7,
    p = 2, q = 1, r = 5, s = 4, t = 5, u = 3, v = 1, w = 2, x = 1, y = 2, z = 1, ["?"] = 2 }
R.TWO = { "ad", "ah", "am", "an", "as", "at", "aw", "ax", "ay", "be", "by", "do", "eh", "er", "ex", "go", "ha", "he",
    "hi", "ho", "id", "if", "in", "is", "it", "la", "lo", "ma", "me", "mi", "mu", "my", "no", "nu", "of", "oh", "on",
    "or", "ow", "ox", "oy", "pa", "pi", "re", "so", "ta", "ti", "to", "uh", "um", "up", "us", "we", "xi", "ya", "ye", "yo" }

-- premium squares: drawn from one eighth of the board and mirrored. "W3" word ×3, "W2" word ×2, "L3", "L2" letter
local OCT = { ["1,1"] = "W3", ["1,4"] = "L2", ["1,7"] = "W3", ["2,2"] = "W2", ["2,6"] = "L3", ["3,3"] = "W2",
    ["3,7"] = "L2", ["4,4"] = "W2", ["5,5"] = "L3", ["6,6"] = "L2", ["7,7"] = "W2", ["4,7"] = "L2" }
R.PREMIUM = {}
for r = 1, R.N do
    R.PREMIUM[r] = {}
    for c = 1, R.N do
        local a, b = r, c
        if a > 7 then a = 14 - a end
        if b > 7 then b = 14 - b end
        if a > b then a, b = b, a end
        R.PREMIUM[r][c] = OCT[a .. "," .. b]
    end
end

function R.new()
    local bag = {}
    for ch, n in pairs(R.COUNT) do for _ = 1, n do bag[#bag + 1] = ch end end
    for i = #bag, 2, -1 do local j = math.random(i); bag[i], bag[j] = bag[j], bag[i] end
    local S = { bag = bag, racks = { {}, {} }, board = {}, scores = { 0, 0 }, turn = 1, scoreless = 0, over = false, moves = 0 }
    for r = 1, R.N do S.board[r] = {} end
    for p = 1, 2 do R.refill(S, p) end
    return S
end
function R.refill(S, p)
    local rack = S.racks[p]
    while #rack < R.RACK and #S.bag > 0 do rack[#rack + 1] = table.remove(S.bag) end
end
function R.empty(S)
    for r = 1, R.N do for c = 1, R.N do if S.board[r][c] then return false end end end
    return true
end
local function at(S, r, c, pend)
    if r < 1 or c < 1 or r > R.N or c > R.N then return nil end
    return S.board[r][c] or (pend and pend[r * 100 + c])
end

-- Score and check a move. tiles = list of { r, c, ch, blank }. dict(w) -> true for a word.
-- Returns ok, error, { score, words = { { w, score } }, main }
function R.evaluate(S, tiles, dict)
    if #tiles == 0 then return false, "Place some tiles first." end
    local pend = {}
    local sameR, sameC = true, true
    for _, t in ipairs(tiles) do
        if S.board[t[1]][t[2]] then return false, "That square is taken." end
        if pend[t[1] * 100 + t[2]] then return false, "Two tiles on one square." end
        pend[t[1] * 100 + t[2]] = { ch = t[3], blank = t[4], new = true }
        if t[1] ~= tiles[1][1] then sameR = false end
        if t[2] ~= tiles[1][2] then sameC = false end
    end
    if not sameR and not sameC then return false, "Tiles must go in one row or one column." end
    local first = R.empty(S)
    -- direction of the main word
    local d
    if #tiles == 1 then
        local r, c = tiles[1][1], tiles[1][2]
        d = (at(S, r, c - 1) or at(S, r, c + 1)) and 0 or 1
    else d = sameR and 0 or 1 end
    local dr, dc = d == 1 and 1 or 0, d == 0 and 1 or 0
    -- the span from the first to the last tile must have no holes
    local lo, hi = 1e9, -1e9
    for _, t in ipairs(tiles) do local k = d == 0 and t[2] or t[1]; lo = math.min(lo, k); hi = math.max(hi, k) end
    local fixed = d == 0 and tiles[1][1] or tiles[1][2]
    for k = lo, hi do
        local r, c = d == 0 and fixed or k, d == 0 and k or fixed
        if not at(S, r, c, pend) then return false, "The tiles must make one word without gaps." end
    end
    -- touching the tiles already down (or the centre on the first move)
    if first then
        if not pend[R.CENTER * 100 + R.CENTER] then return false, "The first word must cover the centre ★." end
        if #tiles < 2 then return false, "The first word needs at least two letters." end
    else
        local touch = false
        for _, t in ipairs(tiles) do
            local r, c = t[1], t[2]
            if S.board[r - 1] and S.board[r - 1][c] or S.board[r + 1] and S.board[r + 1][c] or S.board[r][c - 1] or S.board[r][c + 1] then touch = true end
        end
        for k = lo, hi do
            local r, c = d == 0 and fixed or k, d == 0 and k or fixed
            if S.board[r][c] then touch = true end
        end
        if not touch then return false, "The word must join the tiles already on the board." end
    end
    -- read a word through (r, c) in direction dd; returns word, score (nil if just one letter)
    local function wordThrough(r, c, dd)
        local ar, ac = dd == 1 and 1 or 0, dd == 0 and 1 or 0
        local sr, sc = r, c
        while at(S, sr - ar, sc - ac, pend) do sr, sc = sr - ar, sc - ac end
        local w, sum, mult, n = {}, 0, 1, 0
        local rr, cc = sr, sc
        while true do
            local t = at(S, rr, cc, pend)
            if not t then break end
            n = n + 1
            w[#w + 1] = t.ch
            local v = t.blank and 0 or R.VALUE[t.ch]
            if t.new then
                local p = R.PREMIUM[rr][cc]
                if p == "L2" then v = v * 2 elseif p == "L3" then v = v * 3 elseif p == "W2" then mult = mult * 2 elseif p == "W3" then mult = mult * 3 end
            end
            sum = sum + v
            rr, cc = rr + ar, cc + ac
        end
        if n < 2 then return nil end
        return table.concat(w), sum * mult
    end
    local words, total = {}, 0
    local mw, ms = wordThrough(tiles[1][1], tiles[1][2], d)
    if not mw then return false, "A word needs at least two letters." end
    words[#words + 1] = { mw, ms }; total = total + ms
    for _, t in ipairs(tiles) do
        local w, s = wordThrough(t[1], t[2], 1 - d)
        if w then words[#words + 1] = { w, s }; total = total + s end
    end
    for _, e in ipairs(words) do
        if not dict(e[1]) then return false, e[1]:upper() .. " isn't in the word list.", { words = words } end
    end
    if #tiles == R.RACK then total = total + R.BINGO end
    return true, nil, { score = total, words = words, main = mw }
end

-- put a checked move down: tiles leave the rack
function R.apply(S, p, tiles, score)
    local rack = S.racks[p]
    for _, t in ipairs(tiles) do
        S.board[t[1]][t[2]] = { ch = t[3], blank = t[4] or nil }
        local want = t[4] and "?" or t[3]
        for i, ch in ipairs(rack) do if ch == want then table.remove(rack, i) break end end
    end
    S.scores[p] = S.scores[p] + score
    R.refill(S, p)
    S.scoreless = score > 0 and 0 or S.scoreless + 1
    S.moves = S.moves + 1
    S.last = { p = p, tiles = tiles, score = score }
    if #rack == 0 and #S.bag == 0 then R.finish(S, p) else S.turn = 3 - p end
end
function R.pass(S, p)
    S.scoreless = S.scoreless + 1
    S.last = { p = p, pass = true }
    if S.scoreless >= 6 then R.finish(S, nil) else S.turn = 3 - p end
end
-- swap letters (list of rack indexes) with the bag; needs a full rack's worth in the bag
function R.exchange(S, p, idx)
    if #S.bag < R.RACK then return false, "Fewer than " .. R.RACK .. " tiles are left in the bag: no swapping now." end
    table.sort(idx, function(a, b) return a > b end)
    local out = {}
    for _, i in ipairs(idx) do out[#out + 1] = table.remove(S.racks[p], i) end
    R.refill(S, p)
    for _, ch in ipairs(out) do table.insert(S.bag, math.random(#S.bag + 1), ch) end
    S.scoreless = S.scoreless + 1
    S.last = { p = p, swap = #out }
    if S.scoreless >= 6 then R.finish(S, nil) else S.turn = 3 - p end
    return true
end
function R.rackValue(rack)
    local v = 0
    for _, ch in ipairs(rack) do v = v + R.VALUE[ch] end
    return v
end
-- the end: everyone loses what is left on their rack; whoever went out gains the other's
function R.finish(S, out)
    S.over = true
    S.final = { [1] = R.rackValue(S.racks[1]), [2] = R.rackValue(S.racks[2]), out = out }
    for p = 1, 2 do S.scores[p] = S.scores[p] - S.final[p] end
    if out then S.scores[out] = S.scores[out] + S.final[1] + S.final[2] - S.final[out] end
end

-- ---------------------------------------------------------------- the computer
-- words: list of words it may play; prepares letter masks once
local A = string.byte("a")
function R.prepare(words)
    local masks = {}
    for i, w in ipairs(words) do
        local m = 0
        for k = 1, #w do m = bit.bor(m, bit.lshift(1, w:byte(k) - A)) end
        masks[i] = m
    end
    return { words = words, masks = masks }
end

-- every legal move for the rack, as { tiles = , score = , word = }
function R.moves(S, rack, dict, prep)
    local N = R.N
    local B = S.board
    local first = R.empty(S)
    local have, blanks = {}, 0
    local rackMask = 0
    for _, ch in ipairs(rack) do
        if ch == "?" then blanks = blanks + 1
        else have[ch] = (have[ch] or 0) + 1; rackMask = bit.bor(rackMask, bit.lshift(1, ch:byte() - A)) end
    end
    local out = {}
    for d = 0, 1 do
        -- for each empty square: which letters keep the crossing word legal (nil = no crossing word)
        local cross, crossScore = {}, {}
        local pr, pc = d == 0 and 1 or 0, d == 1 and 1 or 0 -- perpendicular direction
        for r = 1, N do for c = 1, N do
            if not B[r][c] then
                local up, down = {}, {}
                local rr, cc = r - pr, c - pc
                while rr >= 1 and cc >= 1 and B[rr][cc] do table.insert(up, 1, B[rr][cc]); rr, cc = rr - pr, cc - pc end
                rr, cc = r + pr, c + pc
                while rr <= N and cc <= N and B[rr][cc] do down[#down + 1] = B[rr][cc]; rr, cc = rr + pr, cc + pc end
                if #up + #down > 0 then
                    local pre, post, sc = {}, {}, 0
                    for _, t in ipairs(up) do pre[#pre + 1] = t.ch; if not t.blank then sc = sc + R.VALUE[t.ch] end end
                    for _, t in ipairs(down) do post[#post + 1] = t.ch; if not t.blank then sc = sc + R.VALUE[t.ch] end end
                    local a, b = table.concat(pre), table.concat(post)
                    local ok = {}
                    for k = 0, 25 do local ch = string.char(A + k); if dict(a .. ch .. b) then ok[ch] = true end end
                    cross[r * 100 + c] = ok
                    crossScore[r * 100 + c] = sc
                end
            end
        end end
        local function anchor(r, c)
            if first then return r == R.CENTER and c == R.CENTER end
            return (r > 1 and B[r - 1][c]) or (r < N and B[r + 1][c]) or (c > 1 and B[r][c - 1]) or (c < N and B[r][c + 1])
        end
        for line = 1, N do
            -- the squares of this line
            local fixedCh, isAnchor = {}, {}
            local lineMask, anyAnchor = 0, false
            local lineHave = {}
            for k = 1, N do
                local r, c = d == 0 and line or k, d == 0 and k or line
                local t = B[r][c]
                if t then
                    fixedCh[k] = t.ch
                    lineMask = bit.bor(lineMask, bit.lshift(1, t.ch:byte() - A))
                    lineHave[t.ch] = (lineHave[t.ch] or 0) + 1
                elseif anchor(r, c) then isAnchor[k] = true; anyAnchor = true end
            end
            if anyAnchor then
                local avail = bit.bor(rackMask, lineMask)
                for wi, w in ipairs(prep.words) do
                    local L = #w
                    local miss = bit.band(prep.masks[wi], bit.bnot(avail))
                    local okm = miss == 0
                    if not okm and blanks > 0 then
                        local n = 0
                        while miss ~= 0 do miss = bit.band(miss, miss - 1); n = n + 1 end
                        okm = n <= blanks
                    end
                    if L <= N and okm then
                        -- can the rack plus this line's letters make it at all?
                        local short = 0
                        local need = {}
                        for k = 1, L do local ch = w:sub(k, k); need[ch] = (need[ch] or 0) + 1 end
                        for ch, n in pairs(need) do
                            local extra = n - (have[ch] or 0) - (lineHave[ch] or 0)
                            if extra > 0 then short = short + extra end
                        end
                        if short <= blanks then
                            for s = 1, N - L + 1 do
                                -- no letters touching the ends
                                if not fixedCh[s - 1] and not fixedCh[s + L] then
                                    local ok, usedAnchor, usedFixed, nNew = true, false, false, 0
                                    local use = {}
                                    local bl = blanks
                                    local tiles = {}
                                    for k = 0, L - 1 do
                                        local sq = s + k
                                        local ch = w:sub(k + 1, k + 1)
                                        local f = fixedCh[sq]
                                        if f then
                                            if f ~= ch then ok = false break end
                                            usedFixed = true
                                        else
                                            local r, c = d == 0 and line or sq, d == 0 and sq or line
                                            local cx = cross[r * 100 + c]
                                            if cx and not cx[ch] then ok = false break end
                                            local blank = false
                                            if (use[ch] or 0) < (have[ch] or 0) then use[ch] = (use[ch] or 0) + 1
                                            elseif bl > 0 then bl = bl - 1; blank = true
                                            else ok = false break end
                                            if isAnchor[sq] then usedAnchor = true end
                                            nNew = nNew + 1
                                            tiles[#tiles + 1] = { r, c, ch, blank or nil }
                                        end
                                    end
                                    if ok and nNew > 0 and (usedAnchor or (usedFixed and not first)) and (not first or L >= 2) then
                                        -- score: the main word plus every crossing word
                                        local sum, mult, total = 0, 1, 0
                                        local k2 = 0
                                        for k = 0, L - 1 do
                                            local sq = s + k
                                            local ch = w:sub(k + 1, k + 1)
                                            if fixedCh[sq] then
                                                local r, c = d == 0 and line or sq, d == 0 and sq or line
                                                if not B[r][c].blank then sum = sum + R.VALUE[ch] end
                                            else
                                                k2 = k2 + 1
                                                local t = tiles[k2]
                                                local r, c = t[1], t[2]
                                                local v = t[4] and 0 or R.VALUE[ch]
                                                local p = R.PREMIUM[r][c]
                                                local lv, wm = v, 1
                                                if p == "L2" then lv = v * 2 elseif p == "L3" then lv = v * 3 elseif p == "W2" then wm = 2 elseif p == "W3" then wm = 3 end
                                                sum = sum + lv; mult = mult * wm
                                                local cs = crossScore[r * 100 + c]
                                                if cs then total = total + (cs + lv) * wm end
                                            end
                                        end
                                        total = total + sum * mult
                                        if nNew == R.RACK then total = total + R.BINGO end
                                        out[#out + 1] = { tiles = tiles, score = total, word = w }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

-- level 1..3: the computer's choice among the moves (nil = none)
function R.choose(moves, level, rack)
    if #moves == 0 then return nil end
    if level >= 3 then
        -- best score, but keep a blank unless it earns a lot more
        local best = moves[1]
        for i = 2, math.min(#moves, 40) do
            local m = moves[i]
            local b1, b2 = 0, 0
            for _, t in ipairs(best.tiles) do if t[4] then b1 = b1 + 1 end end
            for _, t in ipairs(m.tiles) do if t[4] then b2 = b2 + 1 end end
            if b2 < b1 and m.score >= best.score - 12 then best = m end
        end
        return best
    end
    -- weaker: a move from part way down the list, short words more often
    local frac = level == 1 and 0.55 or 0.25
    local pool = {}
    for i = 1, #moves do
        local m = moves[i]
        if #m.word <= (level == 1 and 5 or 7) then pool[#pool + 1] = m end
    end
    if #pool == 0 then pool = moves end
    local i = math.max(1, math.floor(#pool * frac * math.random() + 0.5))
    if level == 2 then i = math.max(1, math.floor(math.random() ^ 2 * #pool * frac) + 1) end
    return pool[math.min(i, #pool)]
end
return R
