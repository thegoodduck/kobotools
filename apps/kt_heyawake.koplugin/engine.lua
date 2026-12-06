-- Heyawake engine. N×N grid cut into rectangular rooms (room[i] = room number). Some rooms say how many
-- of their squares are shaded. Shaded squares never touch side to side; white squares form one group;
-- a straight line of white squares never spans more than two rooms.
local E = {}

local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
end

-- cut the board into rectangles of 1..maxArea squares (no side longer than maxSide)
function E.rooms(N)
    local room, rects = {}, {}
    local function cut(r, c, h, w)
        local area = h * w
        local stop = (area <= 3 and math.random() < 0.7) or (area <= 2)
            or (area <= 9 and h <= 4 and w <= 4 and math.random() < 0.6)
            or (area <= 12 and h <= 4 and w <= 4 and math.random() < 0.3)
        if stop then
            rects[#rects + 1] = { r, c, h, w }
            for rr = r, r + h - 1 do for cc = c, c + w - 1 do room[rr * N + cc + 1] = #rects end end
            return
        end
        local horiz
        if h > 4 and w <= 4 then horiz = true elseif w > 4 and h <= 4 then horiz = false
        elseif h == 1 then horiz = false elseif w == 1 then horiz = true
        else horiz = math.random(h + w) <= h end
        if horiz then
            local k = math.random(1, h - 1)
            cut(r, c, k, w); cut(r + k, c, h - k, w)
        else
            local k = math.random(1, w - 1)
            cut(r, c, h, k); cut(r, c + k, h, w - k)
        end
    end
    cut(0, 0, N, N)
    return room, rects
end

-- white squares one group? g: 1 shaded, 0 white, -1 unknown (counts as white when "loose")
local function whiteGroup(N, g, loose)
    local start, total = nil, 0
    for i = 1, N * N do
        if g[i] == 0 then total = total + 1; start = start or i end
        if loose and g[i] == -1 then start = start or i end
    end
    if not start then return true end
    local seen, stack, got = { [start] = true }, { start }, (g[start] == 0 and 1 or 0)
    while #stack > 0 do
        local i = table.remove(stack)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local nb = { r > 0 and i - N, r < N - 1 and i + N, c > 0 and i - 1, c < N - 1 and i + 1 }
        for k = 1, 4 do
            local j = nb[k]
            if j and not seen[j] and (g[j] == 0 or (loose and g[j] == -1)) then
                seen[j] = true; stack[#stack + 1] = j
                if g[j] == 0 then got = got + 1 end
            end
        end
    end
    return got == total
end
E.whiteGroup = whiteGroup

-- runs of white (value 0) squares that span 3+ rooms: list of {cells...}
function E.longRuns(N, room, g)
    local out = {}
    local function scan(cells)
        local run = {}
        local function flush()
            if #run > 1 then
                local changes = 0
                for k = 2, #run do if room[run[k]] ~= room[run[k - 1]] then changes = changes + 1 end end
                if changes > 1 then local t = {} for k, v in ipairs(run) do t[k] = v end out[#out + 1] = t end
            end
            run = {}
        end
        for _, i in ipairs(cells) do if g[i] == 0 then run[#run + 1] = i else flush() end end
        flush()
    end
    for r = 0, N - 1 do local cells = {} for c = 0, N - 1 do cells[#cells + 1] = r * N + c + 1 end scan(cells) end
    for c = 0, N - 1 do local cells = {} for r = 0, N - 1 do cells[#cells + 1] = r * N + c + 1 end scan(cells) end
    return out
end

-- shaded squares touching side to side: list of pairs
function E.touching(N, g)
    local out = {}
    for i = 1, N * N do
        if g[i] == 1 then
            if (i - 1) % N < N - 1 and g[i + 1] == 1 then out[#out + 1] = { i, i + 1 } end
            if i + N <= N * N and g[i + N] == 1 then out[#out + 1] = { i, i + N } end
        end
    end
    return out
end

-- count solutions (up to limit); clue[roomNo] = shaded count or nil
-- budget: give up after that many steps and report "limit" answers (too hard to tell = not unique)
function E.solve(N, room, nrooms, clue, limit, rand, budget)
    limit = limit or 2
    local steps = 0
    local g = {}
    for i = 1, N * N do g[i] = -1 end
    local have, left = {}, {}
    for k = 1, nrooms do have[k] = 0; left[k] = 0 end
    for i = 1, N * N do left[room[i]] = left[room[i]] + 1 end
    local count, first, second = 0, nil, nil
    local function lineOK(i)
        -- the white run ending at i, leftwards and upwards
        local changes, j = 0, i
        while (j - 1) % N > 0 and g[j - 1] == 0 do
            if room[j - 1] ~= room[j] then changes = changes + 1 end
            j = j - 1
        end
        if changes > 1 then return false end
        changes, j = 0, i
        while j - N >= 1 and g[j - N] == 0 do
            if room[j - N] ~= room[j] then changes = changes + 1 end
            j = j - N
        end
        return changes <= 1
    end
    local function rec(i)
        if count >= limit then return end
        steps = steps + 1
        if budget and steps > budget then count = limit; return end
        if i > N * N then
            if whiteGroup(N, g) then
                count = count + 1
                local copy = {}
                for k = 1, N * N do copy[k] = g[k] end
                if not first then first = copy elseif not second then second = copy end
            end
            return
        end
        local rm = room[i]
        left[rm] = left[rm] - 1
        local v0 = (rand and math.random() < rand) and 1 or 0
        for step = 0, 1 do
            local v = (v0 + step) % 2
            local good = true
            if v == 1 then
                if ((i - 1) % N > 0 and g[i - 1] == 1) or (i - N >= 1 and g[i - N] == 1) then good = false end
                if good and clue[rm] and (have[rm] + 1 > clue[rm] or have[rm] + 1 + left[rm] < clue[rm]) then good = false end
            else
                if clue[rm] and have[rm] + left[rm] < clue[rm] then good = false end
            end
            if good then
                g[i] = v
                if v == 1 then have[rm] = have[rm] + 1 end
                if v == 0 then good = lineOK(i) end
                -- a shaded square can cut the white squares apart: check at the end of each row
                if good and (i % N == 0) and not whiteGroup(N, g, true) then good = false end
                if good then rec(i + 1) end
                if v == 1 then have[rm] = have[rm] - 1 end
                g[i] = -1
            end
            if count >= limit then break end
        end
        left[rm] = left[rm] + 1
    end
    rec(1)
    return count, first, second
end

-- a random valid shading for the rooms
function E._shading(N, room)
    return E._sh(N, room)
end
local function shading(N, room)
    local g = {}
    for i = 1, N * N do g[i] = 0 end
    local function canShade(i)
        if g[i] == 1 then return false end
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        if (c > 0 and g[i - 1] == 1) or (c < N - 1 and g[i + 1] == 1) or (r > 0 and g[i - N] == 1) or (r < N - 1 and g[i + N] == 1) then return false end
        g[i] = 1
        local ok = whiteGroup(N, g)
        g[i] = 0
        return ok
    end
    -- first break every long white line, then sprinkle a few more
    for _ = 1, 4 * N * N do
        local long = E.longRuns(N, room, g)
        if #long == 0 then break end
        local run = long[math.random(#long)]
        local cand = {}
        for _, i in ipairs(run) do if canShade(i) then cand[#cand + 1] = i end end
        if #cand == 0 then return nil end
        g[cand[math.random(#cand)]] = 1
    end
    if #E.longRuns(N, room, g) > 0 then return nil end
    local order = {}
    for i = 1, N * N do order[i] = i end
    shuffle(order)
    for _, i in ipairs(order) do if math.random() < 0.25 and canShade(i) then g[i] = 1 end end
    return g
end

-- is g a valid finished shading (ignoring room numbers)?
local function valid(N, room, g)
    return #E.touching(N, g) == 0 and whiteGroup(N, g) and #E.longRuns(N, room, g) == 0
end
local function countsOf(N, room, nrooms, g)
    local clue = {}
    for k = 1, nrooms do clue[k] = 0 end
    for i = 1, N * N do if g[i] == 1 then clue[room[i]] = clue[room[i]] + 1 end end
    return clue
end

local BUDGET = 60000
-- returns room, rects, clue (per room, nil = no number), sol
function E.generate(N, drop)
    drop = drop or 1
    for _ = 1, 400 do
        local room, rects = E.rooms(N)
        local _, sol = E.solve(N, room, #rects, {}, 1, 0.4, BUDGET)
        local unique = false
        -- repair: where another answer differs, change ours so the numbers rule that one out
        for _ = 1, 3 * N do
            if not sol then break end
            local n, _, other = E.solve(N, room, #rects, countsOf(N, room, #rects, sol), 2, nil, BUDGET)
            if n == 1 then unique = true break end
            local diff = {}
            for i = 1, N * N do if other and other[i] ~= sol[i] then diff[#diff + 1] = i end end
            if n == 2 then
                -- the solver found ours plus one more, or two others: flip toward breaking the tie
                local _, a = E.solve(N, room, #rects, countsOf(N, room, #rects, sol), 1, nil, BUDGET)
                diff = {}
                for i = 1, N * N do if other and a and other[i] ~= a[i] then diff[#diff + 1] = i end end
            end
            shuffle(diff)
            local changed = false
            for _, d in ipairs(diff) do
                sol[d] = 1 - sol[d]
                if valid(N, room, sol) then changed = true break end
                sol[d] = 1 - sol[d]
            end
            if not changed then break end
        end
        if unique then
            local clue = countsOf(N, room, #rects, sol)
            do
                local order = {}
                for k = 1, #rects do order[k] = k end
                shuffle(order)
                local dropped, most = 0, math.floor(#rects * drop)
                for _, k in ipairs(order) do
                    if dropped >= most then break end
                    local keep = clue[k]
                    clue[k] = nil
                    if E.solve(N, room, #rects, clue, 2, nil, BUDGET) ~= 1 then clue[k] = keep else dropped = dropped + 1 end
                end
                return room, rects, clue, sol
            end
        end
    end
end

E._sh = shading
return E
