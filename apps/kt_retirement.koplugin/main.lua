-- Retirement Planner: How savings grow to retirement and how long they last after, drawn as a colour chart
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.retirement = function(on_close)
    local K = require("ktkit")
    local st = K.settings("retirement")
    local s = st:readSetting("s") or { age = 35, retire = 65, saved = 30000, monthly = 500, ret = 5, spend = 3000, infl = 2.5 }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function sim()
        local bal, pts, age = s.saved, {}, s.age
        local real = (1 + s.ret / 100) / (1 + s.infl / 100) - 1
        local atRetire
        local broke
        while age <= 100 do
            pts[#pts + 1] = { age, bal }
            if age < s.retire then bal = bal * (1 + real) + s.monthly * 12
            else if not atRetire then atRetire = bal end bal = bal * (1 + real) - s.spend * 12; if bal <= 0 and not broke then broke = age end end
            if bal < 0 then bal = 0 end
            age = age + 1
        end
        return pts, atRetire or bal, broke
    end
    local function paint(bb, x, y, w, h)
        local pts, atR, broke = sim()
        local mx = 1
        for _, p in ipairs(pts) do mx = math.max(mx, p[2]) end
        K.drawText(bb, "At " .. s.retire .. ": " .. K.fmt(atR, 0) .. " (in today's money)", 30, x, y + 6, w, 40, K.C.green, true)
        K.drawText(bb, broke and ("Money runs out at age " .. broke) or "Money lasts past 100 ✓", 28, x, y + 48, w, 40, broke and K.C.red or K.C.green, true)
        local cx, cy, cw, ch = x + 80, y + 100, w - 110, math.floor(h * 0.5)
        K.box(bb, cx, cy, cw, ch, K.WHITE, K.GRAY, 2)
        local n = #pts
        local bw = cw / n
        for i, p in ipairs(pts) do
            local hh = math.floor(ch * p[2] / mx)
            K.fill(bb, cx + (i - 1) * bw, cy + ch - hh, math.max(1, math.ceil(bw) - 1), hh, p[1] < s.retire and K.C.blue or K.C.orange)
        end
        K.drawTextL(bb, K.fmt(mx / 1000, 0) .. "k", 18, x + 10, cy, K.DARK)
        for _, a in ipairs({ s.age, s.retire, 100 }) do local i = a - s.age; K.drawText(bb, tostring(a), 18, cx + i * bw - 30, cy + ch + 4, 60, 24, K.DARK) end
        local ty = cy + ch + 40
        local lines = { string.format("Saving %s a month from age %d, earning %s%% a year (%s%% inflation).", K.fmt(s.monthly, 0), s.age, K.fmt(s.ret, 1), K.fmt(s.infl, 1)),
            string.format("Spending %s a month in retirement (4%% rule suggests %s).", K.fmt(s.spend, 0), K.fmt(atR * 0.04 / 12, 0)),
            "Blue: saving years · orange: retirement. Figures are in today's money; illustration only." }
        for i, l in ipairs(lines) do K.drawWrapped(bb, l, 22, x + 20, ty + (i - 1) * 60, w - 40, i == 3 and K.GRAY or K.BLACK) end
    end
    G = K.game{ title = "Retirement Planner", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "You…", callback = function() K.form("About you", { { "Age now", s.age, num = true }, { "Retire at", s.retire, num = true }, { "Saved so far", s.saved, num = true }, { "Saving per month", s.monthly, num = true } }, function(v)
              s.age = K.clamp(math.floor(tonumber(v[1]) or s.age), 15, 90); s.retire = K.clamp(math.floor(tonumber(v[2]) or s.retire), s.age, 95); s.saved = tonumber(v[3]) or s.saved; s.monthly = tonumber(v[4]) or s.monthly; save(); G.redraw(true)
          end) end },
          { text = "Assumptions…", callback = function() K.form("Assumptions", { { "Return % per year", s.ret, num = true }, { "Inflation %", s.infl, num = true }, { "Spending per month in retirement", s.spend, num = true } }, function(v)
              s.ret = tonumber(v[1]) or s.ret; s.infl = tonumber(v[2]) or s.infl; s.spend = tonumber(v[3]) or s.spend; save(); G.redraw(true)
          end) end } } } }
    G.set("Not financial advice — just arithmetic"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_retirement", is_doc_only = false }
