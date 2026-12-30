-- Day Planner: Hour-by-hour plan for today with colour blocks and a now marker
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("dayplanner")
    local day = K.today()
    local plans = st:readSetting("plans") or {}
    local G
    local START, END = 6, 23
    local CATS = { { "Work", K.C.lblue }, { "Personal", K.C.lgreen }, { "Meeting", K.C.lorange }, { "Exercise", K.C.lpink }, { "Rest", K.C.lpurple } }
    local function slots() plans[day] = plans[day] or {}; return plans[day] end
    local function save()
        -- keep only the last 30 days
        local keep = {}
        for d, v in pairs(plans) do if K.dayNum(d) and K.dayNum(K.today()) - K.dayNum(d) < 30 then keep[d] = v end end
        plans = keep; st:saveSetting("plans", plans); st:flush()
    end
    -- two columns of 9 hours (06-14, 15-23), so each hour is a tall enough touch target
    local COLS = 2
    local PER = math.ceil((END - START + 1) / COLS)
    local function paint(bb, x, y, w, h)
        local n = END - START + 1
        local cw, rh = math.floor(w / COLS), math.floor(h / PER)
        local now = os.date("*t")
        local s = slots()
        for i = 0, n - 1 do
            local hr = START + i
            local cx = x + math.floor(i / PER) * cw
            local yy = y + (i % PER) * rh
            K.drawText(bb, string.format("%02d:00", hr), 26, cx, yy, 100, rh, K.DARK, true)
            local e = s[tostring(hr)]
            local cat = e and CATS[e.c] or CATS[1]
            K.rbox(bb, cx + 104, yy + 3, cw - 114, rh - 6, e and cat[2] or K.WHITE, K.LIGHT, 1, 8)
            if e then K.drawWrapped(bb, e.t, 26, cx + 116, yy + 12, cw - 138, K.BLACK, false, 1.2) end
            if day == K.today() and now.hour == hr then
                local my = yy + math.floor(rh * now.min / 60)
                K.fill(bb, cx + 96, my - 2, cw - 106, 5, K.C.red)
                K.circle(bb, cx + 96, my, 10, K.C.red)
            end
        end
    end
    local function tap(tx, ty)
        local cw, rh = math.floor(G.bw / COLS), math.floor(G.bh / PER)
        local c, r = math.floor(tx / cw), math.floor(ty / rh)
        if c < 0 or c >= COLS or r < 0 or r >= PER then return end
        local hr = START + c * PER + r
        if hr > END then return end
        local s = slots()
        local e = s[tostring(hr)]
        K.input(string.format("%s %02d:00", day, hr), "what's planned (empty = clear)", function(t)
            if t == "" then s[tostring(hr)] = nil; save(); G.redraw(); return end
            local names = {} for i, c in ipairs(CATS) do names[i] = c[1] end
            K.choose("Category", names, function(ci) s[tostring(hr)] = { t = t, c = ci }; save(); G.redraw() end)
        end, e and e.t or "")
    end
    local function shift(dd) day = K.ymd(K.dayNum(day) + dd); G.set(day == K.today() and ("Today · " .. day) or day); G.redraw(true) end
    G = K.game{ title = "Day Planner", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀ Day", callback = function() shift(-1) end }, { text = "Today", callback = function() day = K.today(); shift(0) end }, { text = "Day ▶", callback = function() shift(1) end } } } }
    G.set("Today · " .. day); G.show()
end
