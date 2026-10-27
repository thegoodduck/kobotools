-- kobotools: loan / mortgage calculator
-- Principal, annual rate, term (years or months) and an optional extra monthly payment give
-- the monthly payment, total interest, payoff time and a paged amortization table
-- (per year, or per month via a toggle). Inputs go through InputDialog with a number pad.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

---------------------------------------------------------------------------- maths
local function round2(x) return math.floor(x * 100 + 0.5) / 100 end

-- 1234567.891 -> "1,234,567.89"
local function money(x)
    local neg = x < 0
    x = round2(math.abs(x))
    local whole = math.floor(x)
    local cents = math.floor((x - whole) * 100 + 0.5)
    if cents >= 100 then whole = whole + 1; cents = cents - 100 end
    local s = string.format("%d", whole)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (neg and "-" or "") .. out .. string.format(".%02d", cents)
end
local function moneyShort(x) -- no cents, for narrow table columns
    local m = money(x)
    return (m:gsub("%.%d%d$", ""))
end

-- standard amortizing payment for n months at monthly rate r
local function payment(P, r, n)
    if n <= 0 then return 0 end
    if r <= 0 then return round2(P / n) end
    return round2(P * r / (1 - (1 + r) ^ (-n)))
end

-- Month-by-month schedule. extra is added to every payment. Returns list of
-- { pay, int, prin, bal } plus totals.
local function schedule(P, annual, n, extra)
    local r = annual / 1200
    local pay = payment(P, r, n)
    local rows, bal, tint, tpaid = {}, P, 0, 0
    local m = 0
    while bal > 0.005 and m < 2400 do
        m = m + 1
        local int = round2(bal * r)
        local p = pay + extra
        if p >= bal + int or m >= n and extra == 0 then p = bal + int end -- final payment
        local prin = p - int
        if prin < 0 then prin = 0 end -- payment cannot cover interest (should not happen)
        bal = round2(bal - prin)
        if bal < 0.005 then bal = 0 end
        tint = tint + int
        tpaid = tpaid + p
        rows[m] = { pay = p, int = int, prin = prin, bal = bal }
    end
    return { rows = rows, months = m, interest = round2(tint), paid = round2(tpaid), pay = pay }
end

local function span(months)
    local y, mo = math.floor(months / 12), months % 12
    local parts = {}
    if y > 0 then parts[#parts + 1] = y .. (y == 1 and " year" or " years") end
    if mo > 0 or y == 0 then parts[#parts + 1] = mo .. (mo == 1 and " month" or " months") end
    return table.concat(parts, " ")
end

---------------------------------------------------------------------------- app
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.loancalc = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Geom = require("ui/geometry")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local RightContainer = require("ui/widget/container/rightcontainer")

    local settings = UI.settings(KT, "loancalc")
    local st = settings:readSetting("st")
    if type(st) ~= "table" then st = {} end
    st.principal = tonumber(st.principal) or 250000
    st.rate = tonumber(st.rate) or 6.5
    st.term = tonumber(st.term) or 30
    st.months = st.months == true          -- term unit: false = years, true = months
    st.extra = tonumber(st.extra) or 0
    local view = "main"                    -- main | table
    local monthly = false                  -- table granularity
    local page = 1
    local app
    local gap = 12

    local function save() settings:saveSetting("st", st); settings:flush() end
    local function termMonths() return math.max(1, math.floor(st.term * (st.months and 1 or 12) + 0.5)) end
    local function numStr(v)
        if v == math.floor(v) then return string.format("%d", v) end
        return (string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", ""))
    end

    local cache
    local function calc()
        if not cache then
            local n = termMonths()
            cache = {
                base = schedule(st.principal, st.rate, n, 0),
                extra = st.extra > 0 and schedule(st.principal, st.rate, n, st.extra) or nil,
            }
        end
        return cache
    end

    ---------------------------------------------------------------- input rows
    local function ask(title, cur, lo, hi, apply)
        UI.input{ title = title, text = cur, number = true, ok = "Set", cb = function(t)
            local v = tonumber((t or ""):gsub(",", "."):match("^%s*(.-)%s*$"))
            if not v or v < lo or v > hi then
                UI.info(title .. ": enter a number from " .. numStr(lo) .. " to " .. numStr(hi) .. ".", 3)
                return
            end
            apply(v); cache = nil; page = 1; save(); app:rebuild()
        end }
    end

    local function fieldRow(inner, label, value, cb)
        local lw = 470
        local vw = inner - lw - 50
        local w = UI.hrow({
            LeftContainer:new{ dimen = Geom:new{ w = lw, h = 92 }, UI.text(label, 32, { max_width = lw - 10 }) },
            RightContainer:new{ dimen = Geom:new{ w = vw, h = 92 }, UI.text(value, 40, { bold = true, max_width = vw - 10 }) },
        }, 0)
        return UI.btn{ widget = w, w = inner, h = 92, size = 34, cb = cb, align = "left" }
    end

    local function resultLine(inner, label, value, big)
        local vw = math.floor(inner * 0.46)
        local h = big and 84 or 66
        return UI.hrow({
            LeftContainer:new{ dimen = Geom:new{ w = inner - vw, h = h },
                UI.text(label, big and 32 or 30, { max_width = inner - vw - 10 }) },
            RightContainer:new{ dimen = Geom:new{ w = vw, h = h },
                UI.text(value, big and 46 or 36, { bold = true, max_width = vw - 10 }) },
        }, 0)
    end

    ---------------------------------------------------------------- main view
    local function buildMain(inner)
        local c = calc()
        local b, e = c.base, c.extra
        local col = {}
        local function add(w) col[#col + 1] = w end
        add(UI.vspace(10))
        add(fieldRow(inner, "Loan amount", money(st.principal), function()
            ask("Loan amount", numStr(st.principal), 1, 1e10, function(v) st.principal = v end)
        end))
        add(UI.vspace(gap))
        add(fieldRow(inner, "Annual rate", numStr(st.rate) .. " %", function()
            ask("Annual interest rate (%)", numStr(st.rate), 0, 100, function(v) st.rate = v end)
        end))
        add(UI.vspace(gap))
        local tw = inner - 260 - gap
        add(UI.hrow({
            UI.btn{ widget = UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = tw - 30, h = 92 },
                UI.text("Term   " .. numStr(st.term) .. (st.months and " months" or " years"), 38, { bold = true, max_width = tw - 40 }) }, tw - 30, 92),
                w = tw, h = 92, cb = function()
                    local hi = st.months and 1200 or 100
                    ask("Term in " .. (st.months and "months" or "years"), numStr(st.term), 1, hi, function(v) st.term = v end)
                end, align = "left" },
            UI.btn{ text = st.months and "Months" or "Years", w = 260, h = 92, size = 32, cb = function()
                -- convert the number so the loan stays the same
                if st.months then st.term = math.max(1, math.floor(st.term / 12 * 100 + 0.5) / 100) else st.term = st.term * 12 end
                st.months = not st.months
                if st.term > (st.months and 1200 or 100) then st.term = st.months and 1200 or 100 end
                cache = nil; page = 1; save(); app:rebuild()
            end },
        }, gap))
        add(UI.vspace(gap))
        add(fieldRow(inner, "Extra per month", money(st.extra), function()
            ask("Extra payment per month", numStr(st.extra), 0, 1e9, function(v) st.extra = v end)
        end))
        add(UI.vspace(20))
        add(UI.hline(inner, UI.BLACK))
        add(UI.vspace(10))
        add(resultLine(inner, "Monthly payment", money(b.pay), true))
        if e then
            add(resultLine(inner, "Payment + extra", money(b.pay + st.extra), true))
        end
        local use = e or b
        add(resultLine(inner, "Total interest", money(use.interest)))
        add(resultLine(inner, "Total paid", money(use.paid)))
        local payoff = span(use.months)
        add(resultLine(inner, "Paid off in", payoff))
        local t = os.time()
        local d = os.date("*t", t)
        local ym = d.year * 12 + (d.month - 1) + use.months
        add(resultLine(inner, "Last payment", os.date("%b %Y", os.time{ year = math.floor(ym / 12), month = ym % 12 + 1, day = 15 })))
        if e then
            add(UI.vspace(6))
            local saved = round2(b.interest - e.interest)
            add(UI.para("The extra payment saves " .. money(saved) .. " in interest and " ..
                span(b.months - e.months) .. " compared with no extra payment (" .. span(b.months) .. ").",
                28, inner, { fg = UI.GRAY }))
        end
        add(UI.vspace(16))
        add(UI.btn{ text = "Amortization table", w = inner, h = 110, size = 40, dark = true, cb = function()
            view = "table"; page = 1; app:rebuild()
        end })
        return col
    end

    ---------------------------------------------------------------- table view
    local ROW_H = 58
    local function buildTable(inner, bh)
        local c = calc()
        local s = c.extra or c.base
        local data = {}
        if monthly then
            for i, r in ipairs(s.rows) do
                data[i] = { label = tostring(i), pay = r.pay, prin = r.prin, int = r.int, bal = r.bal }
            end
        else
            local y = 0
            for i, r in ipairs(s.rows) do
                local yi = math.ceil(i / 12)
                if yi ~= y then y = yi; data[y] = { label = tostring(y), pay = 0, prin = 0, int = 0, bal = 0 } end
                local d = data[y]
                d.pay = d.pay + r.pay; d.prin = d.prin + r.prin; d.int = d.int + r.int; d.bal = r.bal
            end
        end
        local fixed = 10 + 90 + gap + 56 + 4 + 12 + 90 + 10
        local nrows = math.max(4, math.floor((bh - fixed) / ROW_H))
        local pages = math.max(1, math.ceil(#data / nrows))
        if page > pages then page = pages end
        local cw = { 100, 224, 224, 224 }
        cw[5] = inner - cw[1] - cw[2] - cw[3] - cw[4]
        local function cell(txt, w, o)
            o = o or {}
            return UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = w, h = ROW_H },
                UI.text(txt, o.size or 28, { bold = o.bold, fg = o.fg, max_width = w - 8 }) }, w, ROW_H)
        end
        local col = { UI.vspace(10) }
        col[#col + 1] = UI.hrow({
            UI.btn{ text = "Back", w = 220, h = 90, size = 32, cb = function() view = "main"; page = 1; app:rebuild() end },
            UI.btn{ text = "Per year", w = math.floor((inner - 220 - 2 * gap) / 2), h = 90, size = 32,
                dark = not monthly, cb = function() monthly = false; page = 1; app:rebuild() end },
            UI.btn{ text = "Per month", w = inner - 220 - 2 * gap - math.floor((inner - 220 - 2 * gap) / 2), h = 90, size = 32,
                dark = monthly, cb = function() monthly = true; page = 1; app:rebuild() end },
        }, gap)
        col[#col + 1] = UI.vspace(gap)
        local g = { fg = UI.GRAY, size = 26 }
        col[#col + 1] = UI.hrow({
            cell(monthly and "Mo" or "Yr", cw[1], g), cell("Paid", cw[2], g), cell("Principal", cw[3], g),
            cell("Interest", cw[4], g), cell("Balance", cw[5], g),
        }, 0)
        col[#col + 1] = UI.hline(inner, UI.BLACK)
        col[#col + 1] = UI.vspace(4)
        local first = (page - 1) * nrows + 1
        for i = first, math.min(#data, first + nrows - 1) do
            local d = data[i]
            local shade = (i % 2 == 0)
            local row = UI.hrow({
                cell(d.label, cw[1], { bold = true }), cell(moneyShort(d.pay), cw[2]), cell(moneyShort(d.prin), cw[3]),
                cell(moneyShort(d.int), cw[4]), cell(moneyShort(d.bal), cw[5], { bold = true }),
            }, 0)
            col[#col + 1] = row
        end
        col[#col + 1] = UI.vspace(12)
        col[#col + 1] = UI.pager(inner, 90, page, pages, function(pg) page = pg; app:rebuild() end)
        return col
    end

    local function build(a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local col = view == "table" and buildTable(inner, bh) or buildMain(inner)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m, UI.vcol(col, 0) }
    end

    app = UI.app{
        title = "Loan Calculator",
        on_exit = on_close,
        before_exit = function() save() end,
        build = build,
    }
end

return WidgetContainer:extend{ name = "kt_loancalc", is_doc_only = false }
