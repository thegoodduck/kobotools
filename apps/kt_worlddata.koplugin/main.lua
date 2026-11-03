-- World Data: Population, GDP, life expectancy and more for any country as colour charts (World Bank)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.worlddata = function(on_close)
    local K = require("ktkit")
    local COUNTRIES = { { "Canada", "CA" }, { "United States", "US" }, { "Mexico", "MX" }, { "Brazil", "BR" }, { "Argentina", "AR" }, { "United Kingdom", "GB" }, { "France", "FR" },
        { "Germany", "DE" }, { "Italy", "IT" }, { "Spain", "ES" }, { "Netherlands", "NL" }, { "Sweden", "SE" }, { "Poland", "PL" }, { "Ukraine", "UA" }, { "Russia", "RU" }, { "Turkey", "TR" },
        { "Egypt", "EG" }, { "Nigeria", "NG" }, { "Kenya", "KE" }, { "South Africa", "ZA" }, { "India", "IN" }, { "China", "CN" }, { "Japan", "JP" }, { "South Korea", "KR" },
        { "Indonesia", "ID" }, { "Vietnam", "VN" }, { "Australia", "AU" }, { "New Zealand", "NZ" }, { "World", "WLD" } }
    local INDICATORS = { { "Population", "SP.POP.TOTL", 0 }, { "GDP per person (US$)", "NY.GDP.PCAP.CD", 0 }, { "Life expectancy (years)", "SP.DYN.LE00.IN", 1 },
        { "Internet users (%)", "IT.NET.USER.ZS", 1 }, { "Urban population (%)", "SP.URB.TOTL.IN.ZS", 1 }, { "Fertility (births per woman)", "SP.DYN.TFRT.IN", 2 },
        { "Electricity access (%)", "EG.ELC.ACCS.ZS", 1 }, { "Forest area (%)", "AG.LND.FRST.ZS", 1 } }
    local st = K.settings("worlddata")
    local cc, ind = st:readSetting("cc", 1), st:readSetting("ind", 1)
    local series = {}
    local G
    local function load()
        K.work("Loading " .. INDICATORS[ind][1] .. "…", function()
            return K.getJSON("https://api.worldbank.org/v2/country/" .. COUNTRIES[cc][2] .. "/indicator/" .. INDICATORS[ind][2] .. "?format=json&per_page=70")
        end, function(d)
            series = {}
            for _, e in ipairs(d and d[2] or {}) do if tonumber(e.value) then table.insert(series, 1, { tostring(e.date), tonumber(e.value) }) end end
            local last = series[#series]
            G.set(COUNTRIES[cc][1] .. " · " .. INDICATORS[ind][1] .. (last and (": " .. K.fmt(last[2], INDICATORS[ind][3]) .. " (" .. last[1] .. ")") or " — no data"))
            G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if #series == 0 then K.drawText(bb, "No data", 36, x, y, w, h, K.GRAY) return end
        local pts = {}
        for _, e in ipairs(series) do pts[#pts + 1] = e[2] end
        K.lineChart(bb, x, y, w, math.floor(h * 0.62), pts, K.SEQ[(ind - 1) % #K.SEQ + 1], function(v) return v >= 1e9 and (K.fmt(v / 1e9, 1) .. "B") or (v >= 1e6 and (K.fmt(v / 1e6, 1) .. "M") or K.fmt(v, 1)) end)
        K.drawTextL(bb, series[1][1], 22, x + 50, y + math.floor(h * 0.62) + 4, K.DARK)
        local lw = K.textWidth(series[#series][1], 22)
        K.drawTextL(bb, series[#series][1], 22, x + w - 50 - lw, y + math.floor(h * 0.62) + 4, K.DARK)
        -- decade bars
        local bars = {}
        for _, e in ipairs(series) do local yr = tonumber(e[1]); if yr and yr % 10 == 0 then bars[#bars + 1] = { tostring(yr), e[2] } end end
        if series[#series] and tonumber(series[#series][1]) % 10 ~= 0 then bars[#bars + 1] = { series[#series][1], series[#series][2] } end
        K.bars(bb, x, y + math.floor(h * 0.68), w, math.floor(h * 0.32), bars, K.SEQ, function(v) return v >= 1e9 and (K.fmt(v / 1e9, 1) .. "B") or (v >= 1e6 and (K.fmt(v / 1e6, 0) .. "M") or K.fmt(v, INDICATORS[ind][3])) end)
    end
    G = K.game{ title = "World Data", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Country…", callback = function() local n = {} for i, c in ipairs(COUNTRIES) do n[i] = c[1] end K.choose("Country", n, function(i) cc = i; st:saveSetting("cc", i); st:flush(); load() end) end },
          { text = "Indicator…", callback = function() local n = {} for i, c in ipairs(INDICATORS) do n[i] = c[1] end K.choose("Indicator", n, function(i) ind = i; st:saveSetting("ind", i); st:flush(); load() end) end },
          { text = "Next ▶", callback = function() ind = ind % #INDICATORS + 1; st:saveSetting("ind", ind); st:flush(); load() end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_worlddata", is_doc_only = false }
