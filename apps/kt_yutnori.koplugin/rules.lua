-- Yut Nori rules. Stations: outer O0..O19 (O0 = the start corner, bottom right; anticlockwise),
-- diagonal from O5 (top right): A1 A2 C F1 F2 → O15; from O10 (top left): D1 D2 C E1 E2 → O0. HOME = not entered,
-- END = finished. A piece that ends a move on O5, O10 or C takes the short way next time.
local R = {}
R.NODES = { "O0", "O1", "O2", "O3", "O4", "O5", "O6", "O7", "O8", "O9", "O10", "O11", "O12", "O13", "O14", "O15", "O16", "O17", "O18", "O19",
    "A1", "A2", "C", "F1", "F2", "D1", "D2", "E1", "E2" }
local function step(node, prev, first)
    if node == "HOME" then return "O1" end
    if first then
        if node == "O5" then return "A1" end
        if node == "O10" then return "D1" end
        if node == "C" then return "E1" end
    end
    if node == "C" then return prev == "A2" and "F1" or "E1" end
    local o = node:match("^O(%d+)$")
    if o then
        o = tonumber(o)
        if o == 0 then return "END" end
        if o == 19 then return "O0" end
        return "O" .. (o + 1)
    end
    local NEXT = { A1 = "A2", A2 = "C", F1 = "F2", F2 = "O15", D1 = "D2", D2 = "C", E1 = "E2", E2 = "O0" }
    return NEXT[node]
end
-- where a piece at node goes with n steps (O0 reached from the board counts as passed only on a further step)
function R.dest(node, n)
    local prev, cur = nil, node
    -- a piece sitting on O0 after going round is one step from home
    for k = 1, n do
        local nx = step(cur, prev, k == 1)
        prev, cur = cur, nx
        if cur == "END" then return "END" end
    end
    return cur
end
-- throws: do 1, gae 2, geol 3, yut 4, mo 5 (four fair sticks: 4/16 6/16 4/16 1/16 1/16)
R.THROW = { "Do", "Gae", "Geol", "Yut", "Mo" }
function R.throw()
    local up = 0
    for _ = 1, 4 do if math.random() < 0.5 then up = up + 1 end end
    -- number of flat sides up: 1 do, 2 gae, 3 geol, 4 yut, 0 mo
    return up == 0 and 5 or up
end

-- state: pos[p][k] = node of piece k of player p ("HOME", node name, "END")
function R.new()
    local pos = { {}, {} }
    for p = 1, 2 do for k = 1, 4 do pos[p][k] = "HOME" end end
    return { pos = pos }
end
-- pieces of p stacked with piece k (same node on the board)
function R.stack(s, p, k)
    local node = s.pos[p][k]
    local out = {}
    if node == "HOME" or node == "END" then return { k } end
    for j = 1, 4 do if s.pos[p][j] == node then out[#out + 1] = j end end
    return out
end
-- move piece k (with its stack) by n; returns captured count
function R.move(s, p, k, n)
    local from = s.pos[p][k]
    local to = R.dest(from, n)
    for _, j in ipairs(R.stack(s, p, k)) do s.pos[p][j] = to end
    local cap = 0
    if to ~= "END" then
        for j = 1, 4 do if s.pos[3 - p][j] == to then s.pos[3 - p][j] = "HOME"; cap = cap + 1 end end
    end
    return cap, to
end
function R.done(s, p)
    for k = 1, 4 do if s.pos[p][k] ~= "END" then return false end end
    return true
end
-- steps still to go from a node (shortest way), for the computer's planning
local function togo(node)
    if node == "END" then return 0 end
    if node == "HOME" then return 21 end
    local n, cur, prev, first = 0, node, nil, true
    while cur ~= "END" do
        local nx = step(cur, prev, first)
        prev, cur, first = cur, nx, false
        n = n + 1
    end
    return n
end
R.togo = togo
-- the computer: choose (piece, throw index) from the pending throws
function R.choose(s, p, pend)
    local best, bscore
    local seen = {}
    for ti, n in ipairs(pend) do
        for k = 1, 4 do
            local node = s.pos[p][k]
            local key = node .. "|" .. n
            if node ~= "END" and not seen[key] then
                seen[key] = true
                local to = R.dest(node, n)
                local sc = 0
                local stackN = #R.stack(s, p, k)
                if to == "END" then sc = sc + 60 * stackN end
                local caps = 0
                if to ~= "END" then for j = 1, 4 do if s.pos[3 - p][j] == to then caps = caps + 1 end end end
                sc = sc + caps * 80
                -- joining our own pieces
                local join = 0
                if to ~= "END" then for j = 1, 4 do if s.pos[p][j] == to and j ~= k and s.pos[p][j] ~= node then join = join + 1 end end end
                sc = sc + join * 15
                -- progress, and landing on a shortcut corner
                sc = sc + (togo(node) - togo(to)) * 2 * stackN
                if to == "O5" or to == "O10" or to == "C" then sc = sc + 12 end
                -- danger: an enemy piece 1–5 steps behind the landing square
                if to ~= "END" then
                    for j = 1, 4 do
                        local e = s.pos[3 - p][j]
                        if e ~= "END" then
                            for m = 1, 5 do if R.dest(e, m) == to then sc = sc - (m <= 3 and 14 or 4) * stackN break end end
                        end
                    end
                end
                if node == "HOME" then sc = sc + 4 end
                if not best or sc > bscore then best, bscore = { k, ti }, sc end
            end
        end
    end
    return best
end
return R
