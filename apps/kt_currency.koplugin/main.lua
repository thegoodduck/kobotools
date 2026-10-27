-- kobotools: currency converter (Frankfurter / ECB rates, cached for offline use)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

local CURRENCIES = {
    { "AUD", "Australian Dollar" }, { "BGN", "Bulgarian Lev" }, { "BRL", "Brazilian Real" },
    { "CAD", "Canadian Dollar" }, { "CHF", "Swiss Franc" }, { "CNY", "Chinese Yuan" },
    { "CZK", "Czech Koruna" }, { "DKK", "Danish Krone" }, { "EUR", "Euro" },
    { "GBP", "British Pound" }, { "HKD", "Hong Kong Dollar" }, { "HUF", "Hungarian Forint" },
    { "IDR", "Indonesian Rupiah" }, { "ILS", "Israeli Shekel" }, { "INR", "Indian Rupee" },
    { "ISK", "Icelandic Krona" }, { "JPY", "Japanese Yen" }, { "KRW", "South Korean Won" },
    { "MXN", "Mexican Peso" }, { "MYR", "Malaysian Ringgit" }, { "NOK", "Norwegian Krone" },
    { "NZD", "New Zealand Dollar" }, { "PHP", "Philippine Peso" }, { "PLN", "Polish Zloty" },
    { "RON", "Romanian Leu" }, { "SEK", "Swedish Krona" }, { "SGD", "Singapore Dollar" },
    { "THB", "Thai Baht" }, { "TRY", "Turkish Lira" }, { "USD", "US Dollar" }, { "ZAR", "South African Rand" },
}
local NAMES = {}
for _, c in ipairs(CURRENCIES) do NAMES[c[1]] = c[2] end

local URLS = { "https://api.frankfurter.dev/v1/latest", "https://api.frankfurter.app/latest" }

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.currency = function(on_close)
    local H = dofile(plugin_dir .. "/knet.lua")
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local UIManager = require("ui/uimanager")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local Geom = require("ui/geometry")

    local S = H.settings("currency")
    local from = S:readSetting("from") or "USD"
    local to = S:readSetting("to") or "EUR"
    local buf = "1"          -- digits typed into the active field
    local active = "from"    -- which amount box the number pad edits
    local cache = S:readSetting("rates") -- { date=, fetched=, rates={code=per EUR} }
    local app

    local function save()
        S:saveSetting("from", from)
        S:saveSetting("to", to)
        S:saveSetting("rates", cache)
        S:flush()
    end

    -- ---------- rates ----------
    local function fetchRates()
        local lasterr
        for _i, url in ipairs(URLS) do
            local d, err = H.getJSON(url)
            if d and type(d.rates) == "table" then
                local rates = { EUR = 1 }
                local base = d.base or "EUR"
                for k, v in pairs(d.rates) do
                    if type(v) == "number" and v > 0 then rates[k] = v end
                end
                rates[base] = 1
                -- normalise to EUR base if the API ever returns another base
                if base ~= "EUR" and rates.EUR and rates.EUR > 0 then
                    local per_eur = rates.EUR
                    local out = {}
                    for k, v in pairs(rates) do out[k] = v / per_eur end
                    rates = out
                end
                return { date = tostring(d.date or "?"), fetched = os.time(), rates = rates }
            end
            lasterr = err or "unexpected response"
        end
        return nil, lasterr
    end

    local function refresh(silent_ok)
        H.work("Fetching latest rates...", fetchRates, function(r, err)
            if r then
                cache = r
                save()
                app:rebuild()
                UIManager:setDirty(app, "full")
                return
            end
            if cache then
                H.info("Could not update rates:\n" .. tostring(err) .. "\n\nUsing saved rates from " ..
                    tostring(cache.date) .. ".", 6)
            else
                H.info("Could not fetch rates:\n" .. tostring(err), 6)
            end
        end)
    end

    local function age(ts)
        local s = os.time() - (ts or 0)
        if s < 90 then return "just now" end
        if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
        if s < 129600 then return math.floor(s / 3600 + 0.5) .. " h ago" end
        return math.floor(s / 86400 + 0.5) .. " days ago"
    end

    local function rate(a, b)
        if not cache or not cache.rates then return nil end
        local ra, rb = cache.rates[a], cache.rates[b]
        if not ra or not rb then return nil end
        return rb / ra
    end

    -- ---------- formatting ----------
    local function group(intpart)
        local s = intpart
        local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
        return (out:gsub("^,", ""))
    end

    local function fmtBuf(b)
        local ip, dot, fp = b:match("^(%d*)(%.?)(%d*)$")
        if not ip then return b end
        if ip == "" then ip = "0" end
        return group(ip) .. dot .. fp
    end

    local function fmtNum(x)
        if x == nil then return "--" end
        local s
        local ax = math.abs(x)
        if ax >= 1 then s = string.format("%.2f", x)
        elseif ax >= 0.01 then s = string.format("%.4f", x)
        else s = string.format("%.6f", x) end
        local ip, fp = s:match("^(-?%d+)(%.%d+)$")
        if not ip then return s end
        local neg = ip:sub(1, 1) == "-"
        if neg then ip = ip:sub(2) end
        return (neg and "-" or "") .. group(ip) .. fp
    end

    local function amount() return tonumber(buf) or 0 end

    local function converted()
        local r
        if active == "from" then r = rate(from, to) else r = rate(to, from) end
        if not r then return nil end
        return amount() * r
    end

    -- ---------- input ----------
    local function press(k)
        if k == "C" then
            buf = "0"
        elseif k == "<" then
            buf = buf:sub(1, -2)
            if buf == "" then buf = "0" end
        elseif k == "." then
            if not buf:find("%.") then buf = buf .. "." end
        else
            if #buf >= 13 then return end
            if buf == "0" then buf = "" end
            buf = buf .. k
            if buf:find("^%.") then buf = "0" .. buf end
        end
        -- only the display area changes
        app:rebuild(Geom:new{ x = 0, y = 0, w = UI.sw, h = 720 })
    end

    local function pick(which)
        local items = {}
        local m
        local cur = (which == "from") and from or to
        local list = CURRENCIES
        if cache and cache.rates then
            list = {}
            local seen = {}
            for _i, c in ipairs(CURRENCIES) do
                if cache.rates[c[1]] then list[#list + 1] = c; seen[c[1]] = true end
            end
            for code in pairs(cache.rates) do
                if not seen[code] then list[#list + 1] = { code, NAMES[code] or code } end
            end
            table.sort(list, function(a, b) return a[1] < b[1] end)
        end
        for _i, c in ipairs(list) do
            local code = c[1]
            items[#items + 1] = { text = code .. "   " .. c[2], bold = (code == cur),
                mandatory = (code == cur) and "selected" or "",
                callback = function()
                    UIManager:close(m)
                    if which == "from" then from = code else to = code end
                    save()
                    app:rebuild()
                    UIManager:setDirty(app, "ui")
                end }
        end
        items[#items + 1] = { text = "Cancel", callback = function() UIManager:close(m) end }
        m = H.menu{ title = (which == "from") and "From currency" or "To currency", items = items,
            per_page = 9, font_size = 30 }
    end

    local function swap()
        from, to = to, from
        save()
        app:rebuild()
    end

    -- ---------- layout ----------
    local function build(a, bw, bh)
        local m = 20
        local inner = bw - 2 * m
        local cells = {}

        -- status line
        local status
        if cache then
            status = "ECB rates of " .. tostring(cache.date) .. "  -  updated " .. age(cache.fetched)
        else
            status = "No rates yet - tap Refresh (needs Wi-Fi)"
        end

        local function currencyBox(code, which)
            local g = VerticalGroup:new{ align = "center",
                UI.text(code, 44, { bold = true }),
                UI.text(NAMES[code] or "", 20, { fg = UI.GRAY, max_width = 290 }),
            }
            return UI.btn{ widget = g, w = 320, h = 180, border = 3, cb = function() pick(which) end }
        end
        local function amountBox(which, text)
            local is_active = (active == which)
            local w = inner - 320 - 12
            local t = UI.text(text, 60, { bold = true, max_width = w - 40 })
            local right = RightContainer:new{ dimen = Geom:new{ w = w - 30, h = 170 }, t }
            return UI.btn{ widget = right, w = w, h = 180, border = is_active and 6 or 2,
                bg = is_active and UI.WHITE or UI.LGRAY, cb = function()
                    if active ~= which then
                        -- keep the number the user sees: switch editing to the other box
                        local v = converted()
                        if v then buf = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "") end
                        active = which
                        a:rebuild()
                    end
                end }
        end

        local conv = converted()
        local from_text, to_text
        if active == "from" then
            from_text = fmtBuf(buf)
            to_text = fmtNum(conv)
        else
            to_text = fmtBuf(buf)
            from_text = fmtNum(conv)
        end

        local r1 = rate(from, to)
        local r2 = rate(to, from)
        local rate_line = r1 and ("1 " .. from .. " = " .. string.format("%.4f", r1) .. " " .. to ..
            "      1 " .. to .. " = " .. string.format("%.4f", r2) .. " " .. from) or "Rate not available"

        local rows = {}
        rows[#rows + 1] = UI.vspace(6)
        rows[#rows + 1] = UI.text(status, 22, { fg = UI.GRAY, max_width = inner })
        rows[#rows + 1] = UI.vspace(10)
        rows[#rows + 1] = UI.hrow({ currencyBox(from, "from"), amountBox("from", from_text) }, 12)
        rows[#rows + 1] = UI.vspace(10)
        rows[#rows + 1] = UI.hrow({ currencyBox(to, "to"), amountBox("to", to_text) }, 12)
        rows[#rows + 1] = UI.vspace(10)
        rows[#rows + 1] = UI.text(rate_line, 24, { max_width = inner })

        -- number pad
        local kw, gap, kh = math.floor((inner - 3 * 12) / 4), 12, 158
        local function key(label, cb, o)
            o = o or {}
            return UI.btn{ text = label, w = kw, h = kh, size = o.size or 44, cb = cb or function() press(label) end,
                dark = o.dark, bg = o.bg }
        end
        local pad = {
            { key("7"), key("8"), key("9"), key("<", nil, { size = 40, bg = UI.LGRAY }) },
            { key("4"), key("5"), key("6"), key("C", nil, { bg = UI.LGRAY }) },
            { key("1"), key("2"), key("3"), key(".") },
            { key("0"), key("00", function() press("0"); press("0") end),
                key("Swap", swap, { size = 30, bg = UI.LGRAY }),
                key("Refresh", function() refresh() end, { size = 26, bg = UI.LGRAY }) },
        }
        local prow = {}
        for _i, r in ipairs(pad) do prow[#prow + 1] = UI.hrow(r, gap) end
        local padw = UI.vcol(prow, gap)

        return UI.hrow({ UI.hspace(m), UI.vcol({
            UI.vcol(rows, 0), UI.vspace(26), padw,
        }, 0) }, 0)
    end

    app = UI.app{
        title = "Currency",
        on_exit = on_close,
        build = build,
    }

    -- fetch on start when there are no cached rates, or they are older than 12 h
    local stale = (not cache) or (os.time() - (cache.fetched or 0) > 12 * 3600)
    if stale then refresh() end
end

return WidgetContainer:extend{ name = "kt_currency", is_doc_only = false }
