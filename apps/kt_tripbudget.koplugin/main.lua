-- Trip Budget: Travel spending in any currency, converted to your home currency, per day and by category in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tripbudget = function(on_close)
    local K = require("ktkit")
    local st = K.settings("tripbudget")
    local s = st:readSetting("s") or { home = "CAD", budget = 2000, rates = { EUR = 1.5, USD = 1.38, GBP = 1.75 }, cur = "EUR", items = {} }
    local CATS = { "Food", "Stay", "Transport", "Fun", "Shopping", "Other" }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function home(it) return it.amt * (it.cur == s.home and 1 or (s.rates[it.cur] or 1)) end
    local function paint(bb, x, y, w, h)
        local total = 0
        local byCat, byDay = {}, {}
        for _, it in ipairs(s.items) do local v = home(it); total = total + v; byCat[it.cat] = (byCat[it.cat] or 0) + v; byDay[it.d] = (byDay[it.d] or 0) + v end
        K.drawText(bb, string.format("Spent %s of %s %s", K.fmt(total, 0), K.fmt(s.budget, 0), s.home), 32, x, y + 6, w, 44, total > s.budget and K.C.red or K.C.green, true)
        K.rrect(bb, x + 30, y + 56, w - 60, 22, K.LIGHT, 11)
        K.rrect(bb, x + 30, y + 56, math.max(22, math.floor((w - 60) * math.min(1, total / math.max(1, s.budget)))), 22, total > s.budget and K.C.red or K.C.green, 11)
        local vals = {}
        for _, c in ipairs(CATS) do vals[#vals + 1] = { c, byCat[c] or 0 } end
        K.bars(bb, x + 20, y + 100, w - 40, math.floor(h * 0.32), vals, K.SEQ, function(v) return K.fmt(v, 0) end)
        local days = {}
        for d in pairs(byDay) do days[#days + 1] = d end
        table.sort(days)
        local ty = y + 130 + math.floor(h * 0.32)
        K.drawTextL(bb, "Per day (" .. s.home .. ")", 22, x + 20, ty, K.DARK, true)
        local dv = {}
        for i = math.max(1, #days - 9), #days do dv[#dv + 1] = { days[i]:sub(6), byDay[days[i]] } end
        K.bars(bb, x + 20, ty + 30, w - 40, math.floor(h * 0.25), dv, { K.C.blue }, function(v) return K.fmt(v, 0) end)
        if #days > 0 then K.drawText(bb, string.format("Average %s %s per day over %d days", K.fmt(total / #days, 0), s.home, #days), 22, x, y + h - 40, w, 32, K.DARK) end
    end
    G = K.game{ title = "Trip Budget", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "＋ Spend", callback = function() K.choose("Category", CATS, function(ci) K.form(CATS[ci] .. " in " .. s.cur, { { "Amount (" .. s.cur .. ")", "", num = true }, { "Note", "" } }, function(v)
              local a = tonumber(v[1]); if not a then return end
              s.items[#s.items + 1] = { amt = a, cur = s.cur, cat = CATS[ci], note = v[2], d = K.today() }; save(); G.redraw()
          end) end) end },
          { text = "Currency…", callback = function() local o = { s.home .. " (home)" } local codes = { s.home } for c in pairs(s.rates) do o[#o + 1] = c .. " (1 = " .. s.rates[c] .. " " .. s.home .. ")"; codes[#codes + 1] = c end o[#o + 1] = "＋ Add / edit rate"
              K.choose("Paying in", o, function(i) if codes[i] then s.cur = codes[i]; save(); G.set("Paying in " .. s.cur) else K.form("Exchange rate", { { "Currency code", "" }, { "1 unit = how many " .. s.home, "", num = true } }, function(v) if v[1] ~= "" and tonumber(v[2]) then s.rates[v[1]:upper()] = tonumber(v[2]); s.cur = v[1]:upper(); save(); G.redraw() end end) end end) end },
          { text = "Trip…", callback = function() K.form("Trip settings", { { "Home currency", s.home }, { "Budget (home currency)", s.budget, num = true } }, function(v) s.home = v[1]:upper(); s.budget = tonumber(v[2]) or s.budget; save(); G.redraw(true) end) end },
          { text = "List", callback = function() local t = {} for k = #s.items, 1, -1 do local it = s.items[k]; t[#t + 1] = string.format("%s  %s %s %s = %s %s  %s", it.d, it.cat, K.fmt(it.amt, 2), it.cur, K.fmt(home(it), 2), s.home, it.note or "") end K.viewer("Expenses", #t > 0 and table.concat(t, "\n") or "Nothing yet.") end } } } }
    G.set("Paying in " .. s.cur); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_tripbudget", is_doc_only = false }
