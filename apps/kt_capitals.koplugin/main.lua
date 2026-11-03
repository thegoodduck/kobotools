-- Capitals Quiz: World capital cities quiz with four choices, streaks and continents
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.capitals = function(on_close)
    local K = require("ktkit")
    K.seed()
    local DATA = {
        Europe = { { "France", "Paris" }, { "Germany", "Berlin" }, { "Italy", "Rome" }, { "Spain", "Madrid" }, { "Portugal", "Lisbon" }, { "Netherlands", "Amsterdam" }, { "Belgium", "Brussels" }, { "Austria", "Vienna" },
            { "Switzerland", "Bern" }, { "Poland", "Warsaw" }, { "Czechia", "Prague" }, { "Hungary", "Budapest" }, { "Greece", "Athens" }, { "Sweden", "Stockholm" }, { "Norway", "Oslo" }, { "Denmark", "Copenhagen" },
            { "Finland", "Helsinki" }, { "Ireland", "Dublin" }, { "Ukraine", "Kyiv" }, { "Romania", "Bucharest" }, { "Bulgaria", "Sofia" }, { "Croatia", "Zagreb" }, { "Serbia", "Belgrade" }, { "Iceland", "Reykjavik" }, { "Estonia", "Tallinn" }, { "Latvia", "Riga" }, { "Lithuania", "Vilnius" }, { "Slovakia", "Bratislava" }, { "Slovenia", "Ljubljana" } },
        Asia = { { "Japan", "Tokyo" }, { "China", "Beijing" }, { "India", "New Delhi" }, { "South Korea", "Seoul" }, { "Thailand", "Bangkok" }, { "Vietnam", "Hanoi" }, { "Indonesia", "Jakarta" }, { "Philippines", "Manila" },
            { "Malaysia", "Kuala Lumpur" }, { "Pakistan", "Islamabad" }, { "Bangladesh", "Dhaka" }, { "Iran", "Tehran" }, { "Iraq", "Baghdad" }, { "Saudi Arabia", "Riyadh" }, { "Turkey", "Ankara" }, { "Israel", "Jerusalem" }, { "Mongolia", "Ulaanbaatar" }, { "Nepal", "Kathmandu" }, { "Kazakhstan", "Astana" }, { "Sri Lanka", "Sri Jayawardenepura Kotte" } },
        Africa = { { "Egypt", "Cairo" }, { "Nigeria", "Abuja" }, { "Kenya", "Nairobi" }, { "Ethiopia", "Addis Ababa" }, { "South Africa", "Pretoria" }, { "Morocco", "Rabat" }, { "Ghana", "Accra" }, { "Algeria", "Algiers" },
            { "Tanzania", "Dodoma" }, { "Uganda", "Kampala" }, { "Senegal", "Dakar" }, { "Tunisia", "Tunis" }, { "Angola", "Luanda" }, { "Zimbabwe", "Harare" }, { "Mali", "Bamako" }, { "Madagascar", "Antananarivo" }, { "Rwanda", "Kigali" } },
        Americas = { { "USA", "Washington, D.C." }, { "Canada", "Ottawa" }, { "Mexico", "Mexico City" }, { "Brazil", "Brasília" }, { "Argentina", "Buenos Aires" }, { "Chile", "Santiago" }, { "Peru", "Lima" }, { "Colombia", "Bogotá" },
            { "Venezuela", "Caracas" }, { "Ecuador", "Quito" }, { "Bolivia", "Sucre" }, { "Uruguay", "Montevideo" }, { "Paraguay", "Asunción" }, { "Cuba", "Havana" }, { "Jamaica", "Kingston" }, { "Panama", "Panama City" }, { "Costa Rica", "San José" } },
        Oceania = { { "Australia", "Canberra" }, { "New Zealand", "Wellington" }, { "Fiji", "Suva" }, { "Papua New Guinea", "Port Moresby" }, { "Samoa", "Apia" }, { "Tonga", "Nukuʻalofa" } },
    }
    local st = K.settings("capitals")
    local best = st:readSetting("best", 0)
    local region = "World"
    local pool, q, choices, streak, total, right, answered, G
    local function buildPool()
        pool = {}
        for name, l in pairs(DATA) do if region == "World" or region == name then for _, e in ipairs(l) do pool[#pool + 1] = e end end end
    end
    local function nextQ()
        q = pool[math.random(#pool)]
        choices = { q[2] }
        while #choices < 4 do
            local c = pool[math.random(#pool)][2]
            local dup = false for _, x in ipairs(choices) do if x == c then dup = true end end
            if not dup then choices[#choices + 1] = c end
        end
        K.shuffle(choices)
        answered = nil
    end
    local function paint(bb, x, y, w, h)
        K.drawText(bb, "What is the capital of", 34, x, y + 10, w, 50, K.DARK)
        K.drawText(bb, q[1] .. "?", 64, x, y + 60, w, 100, K.C.navy, true)
        local bh = math.floor((h - 240) / 4)
        for i, c in ipairs(choices) do
            local by = y + 190 + (i - 1) * bh
            local col = K.LSEQ[i]
            if answered then if c == q[2] then col = K.C.lgreen elseif i == answered then col = K.C.lred end end
            K.rbox(bb, x + 20, by + 6, w - 40, bh - 12, col, K.BLACK, 3, 20)
            K.drawText(bb, c, 40, x + 20, by + 6, w - 40, bh - 12, K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        if answered then nextQ(); G.set(string.format("%s   streak %d   score %d/%d   best %d", region, streak, right, total, best)); G.redraw(); return end
        local bh = math.floor((G.bh - 240) / 4)
        local i = math.floor((ty - 190) / bh) + 1
        if i < 1 or i > 4 then return end
        answered = i
        total = total + 1
        if choices[i] == q[2] then right = right + 1; streak = streak + 1; if streak > best then best = streak; st:saveSetting("best", best); st:flush() end
            G.set("Correct! Tap for the next one")
        else streak = 0; G.set("No — it's " .. q[2] .. ". Tap to continue") end
        G.redraw()
    end
    streak, total, right = 0, 0, 0
    buildPool(); nextQ()
    G = K.game{ title = "Capitals Quiz", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Region", callback = function() K.choose("Region", { "World", "Europe", "Asia", "Africa", "Americas", "Oceania" }, function(_, r) region = r; buildPool(); nextQ(); streak = 0; G.set(region); G.redraw(true) end) end },
          { text = "Skip", callback = function() nextQ(); G.redraw() end },
          { text = "Reset score", callback = function() streak, total, right = 0, 0, 0; G.set("Score reset"); G.redraw() end } } } }
    G.set("Tap an answer   (best streak " .. best .. ")"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_capitals", is_doc_only = false }
