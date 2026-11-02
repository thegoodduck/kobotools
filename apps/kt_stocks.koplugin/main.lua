-- Stock Quotes: Watchlist of stock, index and FX quotes (Yahoo Finance, delayed)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.stocks = function(on_close)
    local K = require("ktkit")
    local st = K.settings("stocks")
    local list = st:readSetting("list2") or { "^GSPC", "^IXIC", "^DJI", "^FTSE", "AAPL", "MSFT", "GOOGL", "AMZN", "NVDA", "EURUSD=X" }
    local m = K.menu{ title = "Stocks", items = { { text = "Loading…" } }, on_close = on_close }
    local function save() st:saveSetting("list2", list); st:flush() end
    local load
    load = function()
        K.work("Loading quotes…", function()
            local rows = {}
            for _, sym in ipairs(list) do
                local d = K.getJSON("https://query1.finance.yahoo.com/v8/finance/chart/" .. K.urlencode(sym) .. "?range=1d&interval=1d")
                local meta = d and d.chart and d.chart.result and d.chart.result[1] and d.chart.result[1].meta
                rows[#rows + 1] = { sym = sym, meta = meta }
            end
            return rows
        end, function(rows)
            local items = {}
            for i, r in ipairs(rows) do
                local mt = r.meta
                local price, prev = mt and tonumber(mt.regularMarketPrice), mt and tonumber(mt.chartPreviousClose or mt.previousClose)
                local ch = (price and prev and prev > 0) and (price - prev) / prev * 100 or 0
                items[#items + 1] = { text = r.sym .. (mt and mt.shortName and ("  " .. mt.shortName) or ""), mandatory = price and string.format("%s  %s%.2f%%", K.fmt(price, 2), ch >= 0 and "▲" or "▼", math.abs(ch)) or "n/a",
                    callback = function() if mt then K.viewer(r.sym, string.format("%s\n%s %s\nPrice %s\nPrevious close %s\nDay high %s\nDay low %s\n52w high %s\n52w low %s\nVolume %s",
                        mt.longName or mt.shortName or "", mt.fullExchangeName or "", mt.currency or "", K.fmt(price or 0, 4), K.fmt(prev or 0, 4), K.fmt(tonumber(mt.regularMarketDayHigh) or 0, 4),
                        K.fmt(tonumber(mt.regularMarketDayLow) or 0, 4), K.fmt(tonumber(mt.fiftyTwoWeekHigh) or 0, 4), K.fmt(tonumber(mt.fiftyTwoWeekLow) or 0, 4), K.fmt(tonumber(mt.regularMarketVolume) or 0, 0)), { font_size = 30 }) end end,
                    hold_callback = function() K.confirm("Remove " .. r.sym .. "?", function() table.remove(list, i); save(); load() end) end }
            end
            items[#items + 1] = { text = "＋ Add symbol", callback = function() K.input("Symbol", "e.g. IBM, ^N225, BTC-USD, GBPUSD=X", function(t) if t ~= "" then list[#list + 1] = t:upper(); save(); load() end end) end }
            items[#items + 1] = { text = "↻ Refresh", callback = load }
            K.refill(m, "Stocks · " .. os.date("%H:%M") .. " (hold = remove)", items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_stocks", is_doc_only = false }
