-- FX Charts: Exchange-rate history charts for 30 currencies (ECB via Frankfurter)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fxchart = function(on_close)
    local K = require("ktkit")
    local st = K.settings("fxchart")
    local from, to = st:readSetting("from", "EUR"), st:readSetting("to", "USD")
    local days = st:readSetting("days", 90)
    local pts, labels = {}, {}
    local G
    local CUR = { "EUR", "USD", "GBP", "JPY", "CHF", "CAD", "AUD", "NZD", "CNY", "SEK", "NOK", "DKK", "PLN", "CZK", "HUF", "INR", "BRL", "MXN", "ZAR", "KRW", "SGD", "HKD", "TRY", "ILS", "THB", "IDR", "MYR", "PHP", "RON", "ISK" }
    local function load()
        K.work("Loading " .. from .. "/" .. to .. "…", function()
            return K.getJSON("https://api.frankfurter.app/" .. K.ymd(K.dayNum(K.today()) - days) .. "..?from=" .. from .. "&to=" .. to)
        end, function(d)
            pts, labels = {}, {}
            if d and d.rates then
                local keys = {} for k in pairs(d.rates) do keys[#keys + 1] = k end
                table.sort(keys)
                for _, k in ipairs(keys) do pts[#pts + 1] = tonumber(d.rates[k][to]) or 0; labels[#labels + 1] = k end
            end
            local first, last = pts[1], pts[#pts]
            G.set(last and string.format("1 %s = %s %s   %+.2f%% in %d days", from, K.fmt(last, 4), to, first and (last - first) / first * 100 or 0, days) or "Could not load")
            G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        local up = #pts > 1 and pts[#pts] >= pts[1]
        K.lineChart(bb, x, y, w, h - 60, pts, up and K.C.green or K.C.red, function(v) return K.fmt(v, 4) end)
        if #labels > 0 then
            K.drawTextL(bb, labels[1], 22, x + 50, y + h - 50, K.DARK)
            local lw = K.textWidth(labels[#labels], 22)
            K.drawTextL(bb, labels[#labels], 22, x + w - 50 - lw, y + h - 50, K.DARK)
        end
    end
    local function pick(which)
        K.choose(which == "from" and "From currency" or "To currency", CUR, function(_, c)
            if which == "from" then from = c else to = c end
            if from == to then to = from == "USD" and "EUR" or "USD" end
            st:saveSetting("from", from); st:saveSetting("to", to); st:flush(); load()
        end)
    end
    G = K.game{ title = "FX Charts", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "From", callback = function() pick("from") end }, { text = "To", callback = function() pick("to") end }, { text = "⇄ Swap", callback = function() from, to = to, from; load() end } },
        { { text = "30 d", callback = function() days = 30; st:saveSetting("days", days); load() end }, { text = "90 d", callback = function() days = 90; st:saveSetting("days", days); load() end },
          { text = "1 y", callback = function() days = 365; st:saveSetting("days", days); load() end }, { text = "5 y", callback = function() days = 1825; st:saveSetting("days", days); load() end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fxchart", is_doc_only = false }
