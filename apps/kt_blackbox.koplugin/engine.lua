-- Black Box: balls hidden in an N×N box; rays fired from the 4N edge points are absorbed, reflected or deflected.
local E = {}

-- edge points 1..4N: top (left→right), right (top→bottom), bottom (left→right), left (top→bottom).
-- Each gives the square just outside the box and the direction into it.
function E.port(N, k)
    if k <= N then return 0, k, 1, 0 end
    if k <= 2 * N then return k - N, N + 1, 0, -1 end
    if k <= 3 * N then return N + 1, k - 2 * N, -1, 0 end
    return k - 3 * N, 0, 0, 1
end
-- which edge point a square just outside the box is
function E.portAt(N, r, c)
    if r == 0 and c >= 1 and c <= N then return c end
    if c == N + 1 and r >= 1 and r <= N then return N + r end
    if r == N + 1 and c >= 1 and c <= N then return 2 * N + c end
    if c == 0 and r >= 1 and r <= N then return 3 * N + r end
end

-- fire from edge point k into balls (set of r*16+c). Returns "H", "R", or the exit point number.
function E.fire(N, balls, k)
    local r, c, dr, dc = E.port(N, k)
    local function ball(rr, cc) return balls[rr * 16 + cc] end
    local first = true
    for _ = 1, 4 * N * N + 8 do
        local ar, ac = r + dr, c + dc
        if ball(ar, ac) then return "H" end
        -- the two squares diagonally ahead
        local pa, pb = { dc, dr }, { -dc, -dr }
        local A = ball(ar + pa[1], ac + pa[2])
        local B = ball(ar + pb[1], ac + pb[2])
        if A or B then
            if first then return "R" end -- deflected before even entering: reflected
            if A and B then dr, dc = -dr, -dc
            elseif A then dr, dc = -pa[1], -pa[2]
            else dr, dc = -pb[1], -pb[2] end
        else
            r, c = ar, ac
            first = false
            if r < 1 or r > N or c < 1 or c > N then
                local out = E.portAt(N, r, c)
                if out == k then return "R" end
                return out
            end
        end
    end
    return "H" -- never reached: a ray can't loop forever
end

function E.place(N, n)
    local balls, list = {}, {}
    while #list < n do
        local r, c = math.random(N), math.random(N)
        if not balls[r * 16 + c] then balls[r * 16 + c] = true; list[#list + 1] = { r, c } end
    end
    return balls, list
end

-- does the guess give exactly the same answer as the real balls for every ray?
function E.same(N, real, guess)
    for k = 1, 4 * N do if E.fire(N, real, k) ~= E.fire(N, guess, k) then return false end end
    return true
end

return E
