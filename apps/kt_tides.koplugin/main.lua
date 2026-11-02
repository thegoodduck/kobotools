-- Tide Times: High and low tide predictions for US/NOAA stations with a tide curve
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tides = function(on_close)
    local K = require("ktkit")
    local st = K.settings("tides")
    local STATIONS = { { "San Francisco", "9414290" }, { "New York (Battery)", "8518750" }, { "Boston", "8443970" }, { "Seattle", "9447130" }, { "Miami (Virginia Key)", "8723214" },
        { "Los Angeles", "9410660" }, { "Honolulu", "1612340" }, { "Charleston", "8665530" }, { "Portland ME", "8418150" }, { "Anchorage", "9455920" } }
    local station = st:readSetting("station") or STATIONS[1]
    local preds, curve = {}, {}
    local G
    local function load()
        K.work("Loading tides for " .. station[1] .. "…", function()
            local base = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter?application=kobotools&datum=MLLW&time_zone=lst_ldt&units=metric&format=json&station=" .. station[2] .. "&begin_date=" .. os.date("%Y%m%d")
            local hl = K.getJSON(base .. "&range=72&product=predictions&interval=hilo")
            local cv = K.getJSON(base .. "&range=48&product=predictions&interval=h")
            return hl, cv
        end, function(hl, cv)
            preds = hl and hl.predictions or {}
            curve = {}
            for _, p in ipairs(cv and cv.predictions or {}) do curve[#curve + 1] = tonumber(p.v) or 0 end
            G.set(#preds > 0 and (station[1] .. " · next 3 days") or "Could not load tides")
            G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        K.lineChart(bb, x, y, w, math.floor(h * 0.42), curve, K.C.blue, function(v) return K.fmt(v, 1) .. " m" end)
        K.drawTextL(bb, "Next 48 hours (hourly)", 22, x + 60, y + math.floor(h * 0.42) + 4, K.DARK)
        local yy = y + math.floor(h * 0.42) + 50
        for i, p in ipairs(preds) do
            if yy > y + h - 50 then break end
            local high = p.type == "H"
            K.rbox(bb, x, yy, w, 48, high and K.C.lblue or K.C.lbrown, false, 0, 10)
            K.drawTextL(bb, (high and "▲ High  " or "▼ Low   ") .. p.t, 28, x + 16, yy + 8, high and K.C.navy or K.C.brown, true)
            K.drawText(bb, K.fmt(tonumber(p.v) or 0, 2) .. " m", 28, x + w - 200, yy, 190, 48, K.BLACK, true)
            yy = yy + 56
        end
    end
    G = K.game{ title = "Tide Times", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Station", callback = function()
            local names = {} for i, s in ipairs(STATIONS) do names[i] = s[1] end
            names[#names + 1] = "Enter station ID…"
            K.choose("NOAA station", names, function(i)
                if i <= #STATIONS then station = STATIONS[i]; st:saveSetting("station", station); st:flush(); load()
                else K.input("NOAA station ID", "7 digits, see tidesandcurrents.noaa.gov", function(t) station = { "Station " .. t, t }; st:saveSetting("station", station); st:flush(); load() end, "", true) end
            end) end },
          { text = "Refresh", callback = load } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_tides", is_doc_only = false }
