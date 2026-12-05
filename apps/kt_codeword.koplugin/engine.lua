-- Codeword grid maker: a free-form crossword of real words, crossing like a crossword (no letters touching
-- except where words cross).
local E = {}

-- can word w go at (r, c) in direction d (0 across, 1 down)? returns the number of crossings, or nil
local function fits(g, N, w, r, c, d)
    local dr, dc = d == 1 and 1 or 0, d == 0 and 1 or 0
    local L = #w
    local er, ec = r + dr * (L - 1), c + dc * (L - 1)
    if r < 1 or c < 1 or er > N or ec > N then return nil end
    -- the squares just before and after the word must be empty
    local br, bc = r - dr, c - dc
    if br >= 1 and bc >= 1 and g[br][bc] then return nil end
    local ar, ac = er + dr, ec + dc
    if ar <= N and ac <= N and g[ar][ac] then return nil end
    local cross = 0
    for i = 0, L - 1 do
        local rr, cc = r + dr * i, c + dc * i
        local ch = w:sub(i + 1, i + 1)
        local cur = g[rr][cc]
        if cur then
            if cur ~= ch then return nil end
            cross = cross + 1
        else
            -- a new letter: nothing may sit beside it (across the word's direction)
            local s1r, s1c, s2r, s2c = rr + dc, cc + dr, rr - dc, cc - dr
            if s1r <= N and s1c <= N and g[s1r][s1c] then return nil end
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

-- words: list of lowercase words. Returns grid (N×N of letters or false), list of placed words
function E.generate(words, N, tries)
    local byLen = {}
    local pool = {}
    for _, w in ipairs(words) do
        if #w >= 3 and #w <= math.min(8, N) and not w:find("[^a-z]") then pool[#pool + 1] = w end
    end
    local best, bestPlaced, bestFill
    for _ = 1, (tries or 6) do
        local g = {}
        for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = false end end
        local placed, used = {}, {}
        local first
        repeat first = pool[math.random(#pool)] until #first >= 6
        local r0, c0 = math.ceil(N / 2), math.floor((N - #first) / 2) + 1
        place(g, first, r0, c0, 0)
        placed[#placed + 1] = { w = first, r = r0, c = c0, d = 0 }
        used[first] = true
        local fails = 0
        while fails < 4000 do
            local w = pool[math.random(#pool)]
            local ok = false
            if not used[w] then
                -- try crossing each letter of w with a matching grid letter
                local spots = {}
                for r = 1, N do for c = 1, N do
                    local ch = g[r][c]
                    if ch then
                        for i = 1, #w do
                            if w:sub(i, i) == ch then
                                spots[#spots + 1] = { r, c - (i - 1), 0 }
                                spots[#spots + 1] = { r - (i - 1), c, 1 }
                            end
                        end
                    end
                end end
                for i = #spots, 2, -1 do local j = math.random(i) spots[i], spots[j] = spots[j], spots[i] end
                for _, sp in ipairs(spots) do
                    local x = fits(g, N, w, sp[1], sp[2], sp[3])
                    if x then
                        place(g, w, sp[1], sp[2], sp[3])
                        placed[#placed + 1] = { w = w, r = sp[1], c = sp[2], d = sp[3] }
                        used[w] = true
                        ok = true
                        break
                    end
                end
            end
            if ok then fails = 0 else fails = fails + 1 end
            if fails > 0 and fails % 400 == 0 then
                -- dense enough?
                local n = 0
                for r = 1, N do for c = 1, N do if g[r][c] then n = n + 1 end end end
                if n >= N * N * 0.62 then break end
            end
        end
        local n = 0
        for r = 1, N do for c = 1, N do if g[r][c] then n = n + 1 end end end
        if not best or n > bestFill then best, bestPlaced, bestFill = g, placed, n end
    end
    return best, bestPlaced, bestFill
end

-- letters → numbers 1..k (random), and a few letters given to start
function E.code(g, N, given)
    local letters = {}
    for r = 1, N do for c = 1, N do local ch = g[r][c] if ch then letters[ch] = (letters[ch] or 0) + 1 end end end
    local list = {}
    for ch in pairs(letters) do list[#list + 1] = ch end
    table.sort(list)
    for i = #list, 2, -1 do local j = math.random(i) list[i], list[j] = list[j], list[i] end
    local num, sol = {}, {}
    for i, ch in ipairs(list) do num[ch] = i; sol[i] = ch end
    -- start with the given number of mid-frequency letters
    local cand = {}
    for i, ch in ipairs(list) do if letters[ch] >= 2 then cand[#cand + 1] = i end end
    local giv = {}
    for _ = 1, math.min(given or 2, #cand) do
        local k = table.remove(cand, math.random(#cand))
        giv[k] = true
    end
    return num, sol, giv
end
return E
