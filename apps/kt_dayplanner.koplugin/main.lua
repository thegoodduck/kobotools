-- Day Planner: Hour-by-hour plan for today with colour blocks and a now marker
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dayplanner = function(on_close)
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
    local function paint(bb, x, y, w, h)
        local n = END - START + 1
        local rh = math.floor(h / n)
        local now = os.date("*t")
        local s = slots()
        for i = 0, n - 1 do
            local hr = START + i
            local yy = y + i * rh
            K.drawText(bb, string.format("%02d:00", hr), 26, x, yy, 120, rh, K.DARK, true)
            local e = s[tostring(hr)]
            K.rbox(bb, x + 130, yy + 2, w - 130, rh - 4, e and CATS[e.c][2] or K.WHITE, K.LIGHT, 1, 8)
            if e then K.drawTextL(bb, e.t, 28, x + 145, yy + math.floor((rh - 34) / 2), K.BLACK) end
            if day == K.today() and now.hour == hr then
                local my = yy + math.floor(rh * now.min / 60)
                K.fill(bb, x + 120, my - 2, w - 120, 5, K.C.red)
                K.circle(bb, x + 120, my, 10, K.C.red)
            end
        end
    end
    local function tap(tx, ty)
        local n = END - START + 1
        local rh = math.floor(G.bh / n)
        local hr = START + math.floor(ty / rh)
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
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_dayplanner", is_doc_only = false }
