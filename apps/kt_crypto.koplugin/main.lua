-- Crypto Prices: Top cryptocurrencies by market cap with 24h change (CoinGecko)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.crypto = function(on_close)
    local K = require("ktkit")
    local st = K.settings("crypto")
    local cur = st:readSetting("cur", "usd")
    local m = K.menu{ title = "Crypto", items = { { text = "Loading…" } }, on_close = on_close }
    local function load()
        K.work("Loading prices…", function()
            return K.getJSON("https://api.coingecko.com/api/v3/coins/markets?vs_currency=" .. cur .. "&order=market_cap_desc&per_page=50&page=1")
        end, function(data, err)
            if not data then K.info("Could not load: " .. tostring(err)); K.refill(m, "Crypto", { { text = "Retry", callback = load } }) return end
            local items = { { text = "Currency: " .. cur:upper() .. " (tap to change)", callback = function()
                K.choose("Currency", { "usd", "eur", "gbp", "jpy", "cad", "aud", "chf", "btc" }, function(_, c) cur = c; st:saveSetting("cur", c); st:flush(); load() end) end } }
            for i, c in ipairs(data) do
                local ch = c.price_change_percentage_24h or 0
                items[#items + 1] = { text = string.format("%d. %s (%s)", i, c.name, (c.symbol or ""):upper()),
                    mandatory = string.format("%s  %s%.1f%%", K.fmt(c.current_price or 0, 4), ch >= 0 and "▲" or "▼", math.abs(ch)), callback = function()
                    K.viewer(c.name, string.format("Price: %s %s\n24h: %.2f%%\nHigh 24h: %s\nLow 24h: %s\nMarket cap: %s\nVolume: %s\nATH: %s (%s)",
                        K.fmt(c.current_price or 0, 6), cur:upper(), ch, K.fmt(c.high_24h or 0, 6), K.fmt(c.low_24h or 0, 6), K.fmt(c.market_cap or 0, 0), K.fmt(c.total_volume or 0, 0), K.fmt(c.ath or 0, 4), (c.ath_date or ""):sub(1, 10)), { font_size = 30 })
                end }
            end
            K.refill(m, "Crypto · " .. os.date("%H:%M"), items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_crypto", is_doc_only = false }
