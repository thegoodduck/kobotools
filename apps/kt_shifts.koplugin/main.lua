-- Shift Calendar: Repeating shift patterns (e.g. 4 on 4 off, days/nights) shown on a colour month calendar
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.shifts = function(on_close)
    local K = require("ktkit")
    local st = K.settings("shifts")
    local s = st:readSetting("s") or { start = K.today(), pattern = "DDNN----" }
    local month = K.dayNum(K.today())
    local G
    local CODES = { D = { "Day", K.C.yellow }, N = { "Night", K.C.navy }, E = { "Evening", K.C.orange }, ["-"] = { "Off", K.WHITE }, O = { "Off", K.WHITE }, L = { "Long day", K.C.red } }
    local function save() st:saveSetting("s", s); st:flush() end
    local function shiftOn(dn)
        local p = s.pattern
        if #p == 0 then return "-" end
        local k = (dn - K.dayNum(s.start)) % #p
        return p:sub(k + 1, k + 1)
    end
    local function ym(dn) local t = os.date("*t", dn * 86400 + 43200); return t.year, t.month end
    local function paint(bb, x, y, w, h)
        local yr, mo = ym(month)
        local first = K.dayNum(string.format("%04d-%02d-01", yr, mo))
        local nextm = K.dayNum(string.format("%04d-%02d-01", mo == 12 and yr + 1 or yr, mo == 12 and 1 or mo + 1))
        local wd = (tonumber(os.date("%w", first * 86400 + 43200)) + 6) % 7
        K.drawText(bb, os.date("%B %Y", first * 86400 + 43200), 36, x, y + 4, w, 48, K.C.blue, true)
        local cw = math.floor((w - 20) / 7)
        local ch = math.floor((h - 200) / 6)
        for i, n in ipairs({ "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }) do K.drawText(bb, n, 22, x + 10 + (i - 1) * cw, y + 56, cw, 30, K.DARK, true) end
        local count = {}
        for dn = first, nextm - 1 do
            local idx = wd + dn - first
            local cx, cy = x + 10 + (idx % 7) * cw, y + 90 + math.floor(idx / 7) * ch
            local code = shiftOn(dn)
            local info = CODES[code] or { code, K.C.purple }
            count[info[1]] = (count[info[1]] or 0) + 1
            K.rbox(bb, cx + 3, cy + 3, cw - 6, ch - 6, info[2], dn == K.dayNum(K.today()) and K.C.red or K.LIGHT, dn == K.dayNum(K.today()) and 5 or 1, 10)
            local dark = info[2] == K.C.navy or info[2] == K.C.red or info[2] == K.C.purple
            K.drawTextL(bb, tostring(dn - first + 1), 22, cx + 10, cy + 8, dark and K.WHITE or K.BLACK, true)
            if code ~= "-" and code ~= "O" then K.drawText(bb, info[1], 22, cx, cy + ch * 0.45, cw, ch * 0.4, dark and K.WHITE or K.BLACK) end
        end
        local ly = y + 90 + 6 * ch + 10
        local parts = {}
        for name, n in pairs(count) do parts[#parts + 1] = name .. " " .. n end
        table.sort(parts)
        K.drawText(bb, "This month: " .. table.concat(parts, " · "), 22, x, ly, w, 30, K.DARK)
        K.drawText(bb, "Pattern " .. s.pattern .. " from " .. s.start, 20, x, ly + 34, w, 28, K.GRAY)
    end
    local function shift(n) local yr, mo = ym(month); mo = mo + n; if mo == 0 then mo, yr = 12, yr - 1 elseif mo == 13 then mo, yr = 1, yr + 1 end month = K.dayNum(string.format("%04d-%02d-15", yr, mo)); G.redraw() end
    G = K.game{ title = "Shift Calendar", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "◀", callback = function() shift(-1) end }, { text = "Today", callback = function() month = K.dayNum(K.today()); G.redraw() end }, { text = "▶", callback = function() shift(1) end } },
        { { text = "Pattern…", callback = function() K.form("Shift pattern", { { "Pattern: D day, E evening, N night, L long, - off", s.pattern }, { "First day of pattern (YYYY-MM-DD)", s.start } }, function(v)
              if v[1] ~= "" and K.dayNum(v[2]) then s.pattern = v[1]:upper():gsub("%s", ""); s.start = v[2]; save(); G.redraw(true) else K.info("Enter a pattern and a date like 2026-11-03.") end
          end) end },
          { text = "Presets…", callback = function() local P = { { "4 on 4 off (days)", "DDDD----" }, { "2 days 2 nights 4 off", "DDNN----" }, { "Mon–Fri days", "DDDDD--" }, { "Continental (2-2-3)", "DD--DDD--DD---" }, { "Pitman 12h", "LL---LL--LLL--" }, { "Earlies/lates/nights", "EEEEE--NNNNN--DDDDD--" } }
              local o = {} for i, p in ipairs(P) do o[i] = p[1] end
              K.choose("Preset", o, function(i) s.pattern = P[i][2]; save(); G.redraw(true) end) end } } } }
    G.set("Your rota at a glance"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_shifts", is_doc_only = false }
