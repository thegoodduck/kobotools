-- Fill-in maker: a free-form crossword grid (from the Crossword app's maker) whose words are given as a list;
-- a solver makes sure the list fits the grid one way only, giving away words until it does.
-- Words never touch except where they cross, so every run of letters is one of the placed words.
local E = {}

function E.loadWords(path)
    local list, seen = {}, {}
    local f = io.open(path, "r")
    if not f then return list end
    for line in f:lines() do
        local w = line:match("^([a-z]+)$")
        if w and not seen[w] then seen[w] = true; list[#list + 1] = { w = w } end
    end
    f:close()
    return list
end

-- can word w go at (r, c) in direction d (0 across, 1 down)? returns the number of crossings, or nil
local function fits(g, R, C, w, r, c, d)
    local dr, dc = d == 1 and 1 or 0, d == 0 and 1 or 0
    local L = #w
    local er, ec = r + dr * (L - 1), c + dc * (L - 1)
    if r < 1 or c < 1 or er > R or ec > C then return nil end
    -- the squares just before and after the word must be empty
    local br, bc = r - dr, c - dc
    if br >= 1 and bc >= 1 and g[br][bc] then return nil end
    local ar, ac = er + dr, ec + dc
    if ar <= R and ac <= C and g[ar][ac] then return nil end
    local cross = 0
    for i = 0, L - 1 do
        local rr, cc = r + dr * i, c + dc * i
        local ch = w:sub(i + 1, i + 1)
        local cur = g[rr][cc]
        if cur then
            if cur ~= ch then return nil end
            -- two letters in a row already there: it would run along (overlap) a word going the same way
            if i > 0 and g[rr - dr][cc - dc] then return nil end
            cross = cross + 1
        else
            -- a new letter: nothing may sit beside it (across the word's direction)
            local s1r, s1c, s2r, s2c = rr + dc, cc + dr, rr - dc, cc - dr
            if s1r <= R and s1c <= C and g[s1r][s1c] then return nil end
            if s2r >= 1 and s2c >= 1 and g[s2r][s2c] then return nil end
        end
    end
    if cross == L then return nil end
    return cross
end
local function place(g, w, r, c, d)
    local dr, dc = d == 1 and 1 or 0, d == 0 and 1 or 0
    for i = 0, #w - 1 do g[r + dr * i][c + dc * i] = w:sub(i + 1, i + 1) end
end

-- clues: list of { w, clue }. Returns grid (R×C letters or false) and the placed words { w, clue, r, c, d }
function E.generate(clues, R, C, tries)
    local pool = {}
    local maxL = math.max(R, C)
    for _, e in ipairs(clues) do if #e.w >= 3 and #e.w <= maxL then pool[#pool + 1] = e end end
    local best, bestPlaced, bestScore
    for _ = 1, (tries or 12) do
        local g = {}
        for r = 1, R do g[r] = {} for c = 1, C do g[r][c] = false end end
        local placed, used = {}, {}
        -- start with a long word across the middle
        local first
        repeat first = pool[math.random(#pool)] until #first.w >= math.min(6, C - 1) and #first.w <= C
        local r0, c0 = math.ceil(R / 2), math.floor((C - #first.w) / 2) + 1
        place(g, first.w, r0, c0, 0)
        placed[#placed + 1] = { w = first.w, clue = first.clue, r = r0, c = c0, d = 0 }
        used[first.w] = true
        -- passes over the shuffled pool until a whole pass places nothing
        for _ = 1, 5 do
            for i = #pool, 2, -1 do local j = math.random(i); pool[i], pool[j] = pool[j], pool[i] end
            local any = false
            for _, e in ipairs(pool) do
                local w = e.w
                if not used[w] then
                    -- every way of crossing a grid letter; take the spot with the most crossings
                    local bestSpot, bestX
                    for r = 1, R do for c = 1, C do
                        local ch = g[r][c]
                        if ch then
                            for i = 1, #w do
                                if w:byte(i) == ch:byte() then
                                    for d = 0, 1 do
                                        local sr, sc = d == 1 and r - (i - 1) or r, d == 0 and c - (i - 1) or c
                                        local x = fits(g, R, C, w, sr, sc, d)
                                        if x and (not bestX or x > bestX) then bestSpot, bestX = { sr, sc, d }, x end
                                    end
                                end
                            end
                        end
                    end end
                    if bestSpot then
                        place(g, w, bestSpot[1], bestSpot[2], bestSpot[3])
                        placed[#placed + 1] = { w = w, clue = e.clue, r = bestSpot[1], c = bestSpot[2], d = bestSpot[3] }
                        used[w] = true
                        any = true
                    end
                end
            end
            if not any then break end
        end
        local n = 0
        for r = 1, R do for c = 1, C do if g[r][c] then n = n + 1 end end end
        -- letters filled, plus a little for each crossing word
        local score = n + 2 * #placed
        if not best or score > bestScore then best, bestPlaced, bestScore = g, placed, score end
    end
    return best, bestPlaced
end

-- number the word starts in reading order; sets e.num on every word and returns cell → number
function E.number(words, C)
    local starts = {}
    for _, e in ipairs(words) do starts[(e.r - 1) * C + e.c] = true end
    local keys = {}
    for k in pairs(starts) do keys[#keys + 1] = k end
    table.sort(keys)
    local num = {}
    for i, k in ipairs(keys) do num[k] = i end
    for _, e in ipairs(words) do e.num = num[(e.r - 1) * C + e.c] end
    table.sort(words, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.num < b.num end)
    return num
end
-- how many ways can the words go into the slots? (counts up to 2) given: slot index → true (already filled)
-- returns count, one solution (slot → word) and, when there are two, a second one
function E.solve(slots, R, C, given)
    local n = #slots
    local g = {}
    for r = 1, R do g[r] = {} end
    local assign, used = {}, {}
    local byLen = {}
    for i, s in ipairs(slots) do
        local L = #s.w
        byLen[L] = byLen[L] or {}
        table.insert(byLen[L], s.w)
    end
    local function cellsOf(s)
        local t = {}
        for k = 0, #s.w - 1 do t[#t + 1] = s.d == 0 and { s.r, s.c + k } or { s.r + k, s.c } end
        return t
    end
    local cellList = {}
    for i, s in ipairs(slots) do cellList[i] = cellsOf(s) end
    -- letters held per cell with a count (a cell can be set by two slots)
    local cnt = {}
    for r = 1, R do cnt[r] = {} end
    local function put(i, w)
        for k, p in ipairs(cellList[i]) do
            local r, c = p[1], p[2]
            g[r][c] = w:sub(k, k); cnt[r][c] = (cnt[r][c] or 0) + 1
        end
        assign[i] = w; used[w] = (used[w] or 0) + 1
    end
    local function take(i)
        local w = assign[i]
        for _, p in ipairs(cellList[i]) do
            local r, c = p[1], p[2]
            cnt[r][c] = cnt[r][c] - 1
            if cnt[r][c] == 0 then g[r][c] = nil end
        end
        assign[i] = nil; used[w] = used[w] - 1
    end
    local avail = {}
    for _, s in ipairs(slots) do avail[s.w] = (avail[s.w] or 0) + 1 end
    for i in pairs(given or {}) do put(i, slots[i].w) end
    local count, sol1, sol2 = 0, nil, nil
    local function fitsAt(i, w)
        for k, p in ipairs(cellList[i]) do
            local ch = g[p[1]][p[2]]
            if ch and ch ~= w:sub(k, k) then return false end
        end
        return true
    end
    local function rec()
        if count >= 2 then return end
        -- the open slot with the fewest words that fit
        local best, bestList
        for i = 1, n do
            if not assign[i] then
                local list = {}
                local seen = {}
                for _, w in ipairs(byLen[#slots[i].w]) do
                    if not seen[w] and (used[w] or 0) < avail[w] and fitsAt(i, w) then seen[w] = true; list[#list + 1] = w end
                end
                if #list == 0 then return end
                if not best or #list < #bestList then best, bestList = i, list end
                if #list == 1 then break end
            end
        end
        if not best then
            count = count + 1
            local s = {}
            for i = 1, n do s[i] = assign[i] end
            if count == 1 then sol1 = s else sol2 = s end
            return
        end
        for _, w in ipairs(bestList) do
            put(best, w)
            rec()
            take(best)
            if count >= 2 then return end
        end
    end
    rec()
    return count, sol1, sol2
end

-- a puzzle: grid, slots (the placed words) and the slots given away so that the answer is unique
function E.make(words, R, C)
    local grid, slots = E.generate(words, R, C, 8)
    E.number(slots, C)
    local given = {}
    -- start with the longest word given
    local li = 1
    for i, s in ipairs(slots) do if #s.w > #slots[li].w then li = i end end
    given[li] = true
    for _ = 1, #slots do
        local n, a, b = E.solve(slots, R, C, given)
        if n == 1 then break end
        if n == 0 then break end -- cannot happen: the real answer always fits
        -- give away a slot where the two answers differ
        local diff = {}
        for i = 1, #slots do if a[i] ~= b[i] and not given[i] then diff[#diff + 1] = i end end
        if #diff == 0 then break end
        given[diff[math.random(#diff)]] = true
    end
    return grid, slots, given
end
return E
