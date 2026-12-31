-- Number Facts: Trivia, math and date facts about any number. Maths facts are worked out on the Kobo;
-- trivia comes from numbersapi.com when it answers, else a built-in list; date facts from Wikipedia "On this day".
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
    K.seed()
    local G
    local head, fact = nil, ""

    -- ---------------------------------------------------------------- maths, offline
    local function isPrime(n)
        if n < 2 then return false end
        if n % 2 == 0 then return n == 2 end
        for d = 3, math.floor(math.sqrt(n)), 2 do if n % d == 0 then return false end end
        return true
    end
    local function factors(n)
        local out, d = {}, 2
        while d * d <= n do
            local e = 0
            while n % d == 0 do n = n / d; e = e + 1 end
            if e > 0 then out[#out + 1] = e > 1 and (d .. "^" .. e) or tostring(d) end
            d = d + (d == 2 and 1 or 2)
        end
        if n > 1 then out[#out + 1] = tostring(math.floor(n)) end
        return table.concat(out, " × ")
    end
    local function divisors(n)
        local c, s = 0, 0
        for d = 1, math.floor(math.sqrt(n)) do
            if n % d == 0 then
                c = c + 1; s = s + d
                if d * d ~= n then c = c + 1; s = s + n / d end
            end
        end
        return c, s - n
    end
    local function roman(n)
        if n < 1 or n > 3999 then return nil end
        local V = { { 1000, "M" }, { 900, "CM" }, { 500, "D" }, { 400, "CD" }, { 100, "C" }, { 90, "XC" }, { 50, "L" }, { 40, "XL" }, { 10, "X" }, { 9, "IX" }, { 5, "V" }, { 4, "IV" }, { 1, "I" } }
        local out = ""
        for _, v in ipairs(V) do while n >= v[1] do out = out .. v[2]; n = n - v[1] end end
        return out
    end
    local function binary(n) local t = {} repeat t[#t + 1] = n % 2; n = math.floor(n / 2) until n == 0 return string.reverse(table.concat(t)) end
    local function isFib(n) local a, b = 0, 1 while b < n do a, b = b, a + b end return n == 0 or b == n end
    local function happy(n)
        local seen = {}
        while n ~= 1 and not seen[n] do
            seen[n] = true
            local s = 0
            for ch in tostring(n):gmatch("%d") do s = s + tonumber(ch) ^ 2 end
            n = s
        end
        return n == 1
    end
    local function mathFacts(n)
        local f = {}
        if isPrime(n) then f[#f + 1] = n .. " is a prime number: only 1 and itself divide it."
        elseif n > 1 then f[#f + 1] = n .. " = " .. factors(n) end
        if n > 1 and n < 1e9 and not isPrime(n) then
            local c, s = divisors(n)
            f[#f + 1] = string.format("It has %d divisors; the ones below it add up to %d — so it is %s.", c, s,
                s == n and "a PERFECT number" or (s > n and "abundant" or "deficient"))
        end
        local r = math.floor(math.sqrt(n) + 0.5)
        if r * r == n then f[#f + 1] = n .. " is a perfect square: " .. r .. " × " .. r .. "." end
        local cb = math.floor(n ^ (1 / 3) + 0.5)
        if cb * cb * cb == n then f[#f + 1] = n .. " is a cube: " .. cb .. "³." end
        local t = math.floor((math.sqrt(8 * n + 1) - 1) / 2 + 0.5)
        if n > 0 and t * (t + 1) / 2 == n then f[#f + 1] = n .. " is triangular: 1 + 2 + … + " .. t .. "." end
        if isFib(n) then f[#f + 1] = n .. " is a Fibonacci number." end
        local str = tostring(n)
        if #str > 1 and str == str:reverse() then f[#f + 1] = n .. " reads the same backwards (a palindrome)." end
        if happy(n) then f[#f + 1] = n .. " is a happy number: keep summing the squares of its digits and you reach 1." end
        local ds = 0 for ch in str:gmatch("%d") do ds = ds + tonumber(ch) end
        f[#f + 1] = "Its digits add up to " .. ds .. "."
        f[#f + 1] = "In binary it is " .. binary(n) .. ", in hex " .. string.format("%X", n) .. (roman(n) and (", in Roman numerals " .. roman(n)) or "") .. "."
        return f
    end

    -- ---------------------------------------------------------------- trivia, built in
    local TRIVIA = {
        { 0, "0 is the only number that is neither positive nor negative; Indian mathematicians treated it as a number by the 7th century." },
        { 2, "2 is the only even prime number." },
        { 3, "3 is the number of primary colours of light — red, green and blue — that the colour screen in this Kobo mixes." },
        { 4, "4 is the number of chambers in the human heart." },
        { 5, "5 is the number of Platonic solids, the only regular convex polyhedra." },
        { 6, "6 is the number of sides of every cell in a honeycomb." },
        { 7, "7 is the number of colours usually named in a rainbow, and of days in a week." },
        { 8, "8 is the number of legs on a spider and of bits in a byte." },
        { 9, "9 is the number of planets people learned before Pluto was reclassified in 2006." },
        { 11, "11 is the number of players in a football (soccer) team and in a cricket team." },
        { 12, "12 is the number of notes in the Western chromatic scale and of months in a year." },
        { 13, "13 is the number of stripes on the flag of the United States." },
        { 17, "17 is the number of years some periodical cicadas spend underground before emerging." },
        { 18, "18 is the number of holes on a standard golf course." },
        { 20, "20 is the number of faces on an icosahedron, the shape of a classic d20 die." },
        { 23, "23 is how many people you need in a room for a better-than-even chance that two share a birthday." },
        { 24, "24 is the number of carats in pure gold." },
        { 26, "26 is the number of letters in the English alphabet." },
        { 27, "27 is the number of bones in the human hand, wrist included." },
        { 32, "32 is the number of teeth in a full adult set." },
        { 42, "42 is the Answer to the Ultimate Question of Life, the Universe, and Everything, according to Douglas Adams." },
        { 64, "64 is the number of squares on a chessboard." },
        { 88, "88 is the number of keys on a standard piano." },
        { 100, "100 °C is the boiling point of water at sea level." },
        { 118, "118 is the number of chemical elements named so far." },
        { 206, "206 is the number of bones in an adult human skeleton." },
        { 300, "300 dpi is the pixel density of this Kobo's screen." },
        { 360, "360 is the number of degrees in a full turn, chosen long ago because it divides so many ways." },
        { 365, "365 is the number of days in a common year; a leap year adds one." },
        { 404, "404 is the web's 'Not Found' error — which is what numbersapi.com answers these days, hence this built-in list." },
        { 1000, "1000 grams make a kilogram, and 1000 years a millennium." },
        { 1066, "1066 is the year of the Battle of Hastings." },
        { 1440, "1440 is the number of minutes in a day." },
        { 1969, "1969 is the year people first walked on the Moon." },
        { 8849, "8,849 m is the height of Mount Everest from the 2020 survey." },
        { 10000, "10,000 steps a day began as a 1960s Japanese pedometer marketing slogan." },
        { 86400, "86,400 is the number of seconds in a day." },
        { 299792458, "299,792,458 metres per second is the exact speed of light in a vacuum." },
    }
    local function localTrivia(n)
        if n then
            for _, t in ipairs(TRIVIA) do if t[1] == n then return t end end
            return nil
        end
        return TRIVIA[math.random(#TRIVIA)]
    end

    local function show(h, text, source) head, fact = h, text; G.set(source or "Number Facts"); G.redraw(true) end
    local function showMath(n) show(tostring(n), table.concat(mathFacts(n), "\n\n"), "Maths facts · worked out on your Kobo") end
    local function trivia(n)
        K.work("Fetching…", function() return K.fetch("http://numbersapi.com/" .. (n and (n .. "/trivia") or "random/trivia")) end, function(t)
            -- numbersapi is often down; fall back to the built-in list, then to maths facts
            if type(t) == "string" and not t:find("<") and #t > 5 and #t < 600 then
                show(t:match("^(%-?%d+)%s") or (n and tostring(n)), t, "numbersapi.com")
            else
                local lt = localTrivia(n)
                if lt then show(tostring(lt[1]), lt[2], "Built-in trivia")
                elseif n then showMath(n) end
            end
        end)
    end
    local function today()
        K.work("Fetching…", function()
            local d = os.date("*t")
            return K.getJSON(string.format("https://en.wikipedia.org/api/rest_v1/feed/onthisday/events/%02d/%02d", d.month, d.day))
        end, function(data)
            local ev = type(data) == "table" and data.events
            if type(ev) == "table" and #ev > 0 then
                local e = ev[math.random(#ev)]
                show(tostring(e.year or ""), string.format("On %s in %s: %s", os.date("%d %B"), tostring(e.year or "?"), tostring(e.text or "")), "Wikipedia · On this day")
            else
                show(os.date("%d %b"), "Couldn't reach Wikipedia. Today is day " .. os.date("*t").yday .. " of the year.", "Offline")
            end
        end)
    end

    G = K.game{ title = "Number Facts", color = K.C.teal, on_close = on_close, paint = function(bb, x, y, w, h)
        K.rbox(bb, x, y + 20, w, h - 40, K.C.lteal, K.C.teal, 4, 30)
        local ty = y + 70
        if head and head ~= "" and #head <= 14 then
            K.drawText(bb, head, #head > 7 and 90 or 140, x, y + 50, w, 200, K.C.teal, true)
            ty = y + 270
        end
        local paras = {}
        for para in (fact .. "\n\n"):gmatch("(.-)\n\n") do if para ~= "" then paras[#paras + 1] = para end end
        local fs = #fact > 320 and 34 or 40
        for _, para in ipairs(paras) do
            if #paras > 1 then K.drawTextL(bb, "•", fs, x + 36, ty, K.C.teal, true) end
            ty = ty + K.drawWrapped(bb, para, fs, x + (#paras > 1 and 76 or 40), ty, w - (#paras > 1 and 116 or 80), K.BLACK, false, 1.3) + math.floor(fs * 0.5)
        end
    end, rows = { { { text = "Trivia", callback = function() trivia() end },
        { text = "Maths", callback = function() showMath(math.random(2, 2000)) end },
        { text = "Today", callback = today },
        { text = "Number…", callback = function() K.input("Number", "", function(t)
            local n = typed(t, "Number", true)
            if n and n >= 0 and n < 1e12 then trivia(math.floor(n)) end
        end, "", true) end } } } }
    G.set("Number Facts"); G.show()
    showMath(math.random(2, 2000))
end
