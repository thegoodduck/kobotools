-- Triangle Solver: Enter any three sides or angles and see the solved triangle drawn to scale in colour
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local st = K.settings("triangle")
    local v = st:readSetting("v") or { a = 3, b = 4, c = 5 }
    local sol, err
    local G
    local rad, deg = math.rad, math.deg
    local function solveT()
        local a, b, c, A, B, C = v.a, v.b, v.c, v.A, v.B, v.C
        local n = 0
        for _, k in ipairs({ "a", "b", "c", "A", "B", "C" }) do if v[k] then n = n + 1 end end
        if n < 3 then return nil, "Enter three values (at least one side)." end
        if not (a or b or c) then return nil, "At least one side is needed." end
        local note
        -- fill third angle if two are known
        local function third() if A and B and not C then C = 180 - A - B elseif A and C and not B then B = 180 - A - C elseif B and C and not A then A = 180 - B - C end end
        third()
        if (A and A <= 0) or (B and B <= 0) or (C and C <= 0) then return nil, "Angles must add up to less than 180°." end
        if a and b and c then
            if a + b <= c or a + c <= b or b + c <= a then return nil, "These sides cannot form a triangle." end
            A = deg(math.acos((b * b + c * c - a * a) / (2 * b * c))); B = deg(math.acos((a * a + c * c - b * b) / (2 * a * c))); C = 180 - A - B
        elseif A and B and C then
            local k
            if a then k = a / math.sin(rad(A)) elseif b then k = b / math.sin(rad(B)) else k = c / math.sin(rad(C)) end
            a, b, c = k * math.sin(rad(A)), k * math.sin(rad(B)), k * math.sin(rad(C))
        else
            -- two sides + one angle
            local sides = { a = a, b = b, c = c }
            local angs = { a = A, b = B, c = C }
            local inc
            for _, p in ipairs({ { "a", "b", "c" }, { "a", "c", "b" }, { "b", "c", "a" } }) do
                if sides[p[1]] and sides[p[2]] and angs[p[3]] then inc = p end
            end
            if inc then -- SAS: law of cosines for the third side
                local s1, s2, an = sides[inc[1]], sides[inc[2]], angs[inc[3]]
                sides[inc[3]] = math.sqrt(s1 * s1 + s2 * s2 - 2 * s1 * s2 * math.cos(rad(an)))
                a, b, c = sides.a, sides.b, sides.c
                A = deg(math.acos(math.max(-1, math.min(1, (b * b + c * c - a * a) / (2 * b * c))))); B = deg(math.acos(math.max(-1, math.min(1, (a * a + c * c - b * b) / (2 * a * c))))); C = 180 - A - B
            else -- SSA (ambiguous case)
                local known, other
                for _, s in ipairs({ "a", "b", "c" }) do if sides[s] and angs[s] then known = s end end
                for _, s in ipairs({ "a", "b", "c" }) do if sides[s] and s ~= known then other = s end end
                if not known or not other then return nil, "Not enough information." end
                local k = sides[known] / math.sin(rad(angs[known]))
                local sn = sides[other] / k
                if sn > 1 then return nil, "No triangle fits these values." end
                angs[other] = deg(math.asin(sn))
                if sn < 1 and sides[other] > sides[known] then note = "Two triangles fit (ambiguous case); showing the acute one." end
                local last = ({ a = "bc", b = "ac", c = "ab" })[known]
                local rem = last:gsub(other, "")
                angs[rem] = 180 - angs[known] - angs[other]
                if angs[rem] <= 0 then return nil, "No triangle fits these values." end
                sides[rem] = k * math.sin(rad(angs[rem]))
                a, b, c, A, B, C = sides.a, sides.b, sides.c, angs.a, angs.b, angs.c
            end
        end
        local s = (a + b + c) / 2
        local area = math.sqrt(math.max(0, s * (s - a) * (s - b) * (s - c)))
        return { a = a, b = b, c = c, A = A, B = B, C = C, area = area, per = a + b + c, note = note }
    end
    local function recalc() sol, err = solveT() end
    local function paint(bb, x, y, w, h)
        local function row(k, label, val, col, yy)
            K.rrect(bb, x + 20, yy, 26, 26, col, 13)
            K.drawTextL(bb, label .. " = " .. (val and K.fmt(val, 3) or "?") .. ((k == k:upper() and val) and "°" or ""), 28, x + 56, yy - 4, v[k] and K.BLACK or K.C.blue, v[k] ~= nil)
        end
        local CA, CB, CC = K.C.red, K.C.blue, K.C.green
        local th = math.floor(h * 0.62)
        if sol then
            -- C at origin, B along x-axis (side a = CB), A from angle C with side b
            local px = { 0, sol.a, sol.b * math.cos(rad(sol.C)) }
            local py = { 0, 0, sol.b * math.sin(rad(sol.C)) }
            local minx, maxx = math.min(px[1], px[2], px[3]), math.max(px[1], px[2], px[3])
            local maxy = math.max(py[3], 1e-9)
            local sc = math.min((w - 160) / (maxx - minx), (th - 120) / maxy)
            local ox = x + (w - (maxx - minx) * sc) / 2 - minx * sc
            local oy = y + 60 + (th - 120 + maxy * sc) / 2
            local P = {}
            for i = 1, 3 do P[i] = { ox + px[i] * sc, oy - py[i] * sc } end
            K.poly(bb, { P[1][1], P[1][2], P[2][1], P[2][2], P[3][1], P[3][2] }, K.C.lyellow)
            K.line(bb, P[1][1], P[1][2], P[2][1], P[2][2], 5, CA) -- side a: C-B
            K.line(bb, P[1][1], P[1][2], P[3][1], P[3][2], 5, CB) -- side b: C-A
            K.line(bb, P[2][1], P[2][2], P[3][1], P[3][2], 5, CC) -- side c: B-A
            K.circle(bb, P[1][1], P[1][2], 10, CC); K.drawTextL(bb, "C", 30, P[1][1] - 36, P[1][2] - 10, CC, true)
            K.circle(bb, P[2][1], P[2][2], 10, CB); K.drawTextL(bb, "B", 30, P[2][1] + 14, P[2][2] - 10, CB, true)
            K.circle(bb, P[3][1], P[3][2], 10, CA); K.drawTextL(bb, "A", 30, P[3][1] - 10, P[3][2] - 46, CA, true)
        else
            K.drawText(bb, err or "", 30, x, y, w, th, K.C.red, true)
        end
        local yy = y + th + 10
        local s = sol or v
        row("a", "side a", s.a, CA, yy); row("A", "angle A", s.A, CA, yy + 44)
        row("b", "side b", s.b, CB, yy + 88); row("B", "angle B", s.B, CB, yy + 132)
        row("c", "side c", s.c, CC, yy + 176); row("C", "angle C", s.C, CC, yy + 220)
        if sol then
            K.drawTextL(bb, "Area " .. K.fmt(sol.area, 3) .. "   Perimeter " .. K.fmt(sol.per, 3), 28, x + w / 2, yy, K.BLACK, true)
            local kind = (math.abs(sol.a - sol.b) < 1e-6 and math.abs(sol.b - sol.c) < 1e-6) and "Equilateral" or ((math.abs(sol.a - sol.b) < 1e-6 or math.abs(sol.b - sol.c) < 1e-6 or math.abs(sol.a - sol.c) < 1e-6) and "Isosceles" or "Scalene")
            local mx = math.max(sol.A, sol.B, sol.C)
            kind = kind .. ", " .. (math.abs(mx - 90) < 1e-6 and "right" or (mx > 90 and "obtuse" or "acute"))
            K.drawTextL(bb, kind, 28, x + w / 2, yy + 44, K.C.purple, true)
            if sol.note then K.drawWrapped(bb, sol.note, 22, x + w / 2, yy + 92, w / 2 - 20, K.DARK) end
            K.drawWrapped(bb, "Bold values are yours; blue values are solved.", 22, x + w / 2, yy + 176, w / 2 - 20, K.GRAY)
        end
    end
    local function edit(k, label)
        K.input(label .. " (blank = unknown)", k == k:upper() and "degrees" or "length", function(t)
            local n, bad = typed(t, label); if bad then return end
            v[k] = n
            if v[k] and v[k] <= 0 then v[k] = nil end
            st:saveSetting("v", v); st:flush(); recalc(); G.redraw()
        end, v[k] and tostring(v[k]) or "", true)
    end
    recalc()
    G = K.game{ title = "Triangle Solver", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "a", callback = function() edit("a", "Side a") end }, { text = "b", callback = function() edit("b", "Side b") end }, { text = "c", callback = function() edit("c", "Side c") end }, { text = "Clear", callback = function() v = {}; st:saveSetting("v", v); st:flush(); recalc(); G.redraw() end } },
        { { text = "A°", callback = function() edit("A", "Angle A") end }, { text = "B°", callback = function() edit("B", "Angle B") end }, { text = "C°", callback = function() edit("C", "Angle C") end }, { text = "3-4-5", callback = function() v = { a = 3, b = 4, c = 5 }; st:saveSetting("v", v); st:flush(); recalc(); G.redraw() end } } } }
    G.set("Enter any three values: SSS, SAS, ASA, AAS or SSA"); G.show()
end
