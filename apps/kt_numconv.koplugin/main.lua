-- kobotools: number converter
-- Enter a non-negative integer in base 2/8/10/16 (keypad or typed) and see decimal, hex, binary,
-- octal, Roman numerals (1-3999), is-prime, prime factorisation and English words.
-- All arithmetic stays inside 53-bit-safe integers (<= 2^53-1); math.fmod is used for exact modulo.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

local MAX = 9007199254740991 -- 2^53 - 1
local fmod, floor = math.fmod, math.floor
local DIGITS = "0123456789ABCDEF"

-- parse a digit string in a base; returns value or nil, err
local function parse(s, base)
    s = s:upper():gsub("[%s_,]", "")
    if s:sub(1, 2) == "0X" and base == 16 then s = s:sub(3) end
    if s == "" then return 0 end
    local n = 0
    for i = 1, #s do
        local d = DIGITS:find(s:sub(i, i), 1, true)
        if not d or d - 1 >= base then
            return nil, "Invalid digit '" .. s:sub(i, i) .. "' for base " .. base
        end
        d = d - 1
        if n > floor((MAX - d) / base) then
            return nil, "Too large: the limit is 9007199254740991 (2^53 - 1)."
        end
        n = n * base + d
    end
    return n
end

local function toBase(n, base)
    if n == 0 then return "0" end
    local t = {}
    while n > 0 do
        local r = fmod(n, base)
        table.insert(t, 1, DIGITS:sub(r + 1, r + 1))
        n = (n - r) / base
    end
    return table.concat(t)
end

local function group(s, size)
    local out, first = {}, #s % size
    if first > 0 then table.insert(out, s:sub(1, first)) end
    for i = first + 1, #s, size do table.insert(out, s:sub(i, i + size - 1)) end
    return table.concat(out, " ")
end

local function roman(n)
    if n < 1 or n > 3999 then return "n/a (only 1 to 3999)" end
    local map = { {1000,"M"},{900,"CM"},{500,"D"},{400,"CD"},{100,"C"},{90,"XC"},{50,"L"},{40,"XL"},
        {10,"X"},{9,"IX"},{5,"V"},{4,"IV"},{1,"I"} }
    local r = ""
    for _, p in ipairs(map) do
        while n >= p[1] do r = r .. p[2]; n = n - p[1] end
    end
    return r
end

-- trial division with a 6k+/-1 wheel; returns list of {p, e}
local function factor(n)
    local f = {}
    local function try(p)
        if fmod(n, p) == 0 then
            local e = 0
            repeat n = n / p; e = e + 1 until fmod(n, p) ~= 0
            table.insert(f, { p, e })
        end
    end
    try(2); try(3)
    local p = 5
    while p * p <= n do
        try(p); try(p + 2)
        p = p + 6
    end
    if n > 1 then table.insert(f, { n, 1 }) end
    return f
end

local ONES = { "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
    "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen" }
local TENS = { "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety" }
local SCALES = { "", " thousand", " million", " billion", " trillion", " quadrillion" }

local function below1000(n)
    local parts = {}
    local h = floor(n / 100)
    local r = n - h * 100
    if h > 0 then table.insert(parts, ONES[h] .. " hundred") end
    if r > 0 then
        local w
        if r < 20 then w = ONES[r]
        else
            w = TENS[floor(r / 10)]
            if r % 10 > 0 then w = w .. "-" .. ONES[r % 10] end
        end
        table.insert(parts, (h > 0 and "and " or "") .. w)
    end
    return table.concat(parts, " ")
end

local function words(n)
    if n == 0 then return "zero" end
    local chunks = {}
    while n > 0 do
        local c = fmod(n, 1000)
        table.insert(chunks, c)
        n = (n - c) / 1000
    end
    local parts = {}
    for i = #chunks, 1, -1 do
        if chunks[i] > 0 then
            table.insert(parts, below1000(chunks[i]) .. SCALES[i])
        end
    end
    return table.concat(parts, ", ")
end

local function commas(n)
    local s = string.format("%.0f", n)
    local r = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return r
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.numconv = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local FrameContainer = require("ui/widget/container/framecontainer")

    local settings = UI.settings(KT, "numconv")
    local base = settings:readSetting("base") or 10
    local val = settings:readSetting("value") or 0
    if type(val) ~= "number" or val < 0 or val > MAX or val ~= floor(val) then val = 0 end
    local digits = toBase(val, base)
    local app

    local function save()
        settings:saveSetting("base", base)
        settings:saveSetting("value", val)
        settings:flush()
    end

    local function setDigits(s)
        local n, err = parse(s, base)
        if not n then UI.info(err, 3) return false end
        val = n
        digits = toBase(val, base)
        save(); app:rebuild()
        return true
    end

    local function press(d)
        local cur = digits == "0" and "" or digits
        setDigits(cur .. d)
    end

    local function primeInfo(n)
        if n < 2 then return "No", "none" end
        local f = factor(n)
        local isp = (#f == 1 and f[1][2] == 1)
        local parts = {}
        for _, p in ipairs(f) do
            local s = commas(p[1]):gsub(",", "")
            if p[2] > 1 then s = s .. "^" .. p[2] end
            table.insert(parts, s)
        end
        return isp and "Yes" or "No", isp and (string.format("%.0f", n) .. " (prime)") or table.concat(parts, " \u{00D7} ")
    end

    local function build(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local rows = {}
        local gap = 10

        -- base selector
        local bw4 = floor((inner - 3 * gap) / 4)
        local bases = { { 2, "Bin" }, { 8, "Oct" }, { 10, "Dec" }, { 16, "Hex" } }
        local brow = {}
        for _, b in ipairs(bases) do
            table.insert(brow, UI.btn{ text = b[2], w = bw4, h = 84, size = 30, dark = base == b[1],
                cb = function()
                    base = b[1]; digits = toBase(val, base); save(); app:rebuild() end })
        end
        table.insert(rows, UI.hrow(brow, gap))

        -- input display
        local disp = UI.btn{ widget = UI.text(digits == "0" and "0" or digits, 44,
                { max_width = inner - 40 }),
            w = inner, h = 90, border = 3, cb = function()
                UI.input{ title = "Enter number (base " .. base .. ")", text = digits, ok = "Convert",
                    cb = function(t) setDigits(t or "") end }
            end }
        table.insert(rows, disp)

        -- results
        local n = val
        local isp, fac = primeInfo(n)
        local labw = 170
        local function res(label, value)
            return UI.hrow({
                UI.fixed(UI.text(label, 22, { fg = UI.GRAY }), labw, 36),
                UI.para(value, 24, inner - labw),
            }, 0)
        end
        local rl = {
            res("Decimal", commas(n)),
            res("Hex", group(toBase(n, 16), 4)),
            res("Binary", group(toBase(n, 2), 4)),
            res("Octal", toBase(n, 8)),
            res("Roman", roman(n)),
            res("Prime?", isp),
            res("Factors", fac),
            res("Words", words(n)),
        }
        table.insert(rows, UI.vcol(rl, 6))

        return rows, inner, gap
    end

    app = UI.app{
        title = "Number Converter",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            local rows, inner, gap = build(bw, bh)
            local m = UI.margin
            -- keypad: 6 columns x 3 rows (16 digits + Back + Clear)
            local kw = floor((inner - 5 * gap) / 6)
            local kh = 80
            local pad = {}
            for r = 0, 2 do
                local line = {}
                for c = 0, 5 do
                    local i = r * 6 + c
                    if i < 16 then
                        local ch = DIGITS:sub(i + 1, i + 1)
                        table.insert(line, UI.btn{ text = ch, w = kw, h = kh, size = 36,
                            enabled = i < base, cb = function() press(ch) end })
                    elseif i == 16 then
                        table.insert(line, UI.btn{ text = "\u{232B}", w = kw, h = kh, size = 34, cb = function()
                            setDigits(#digits > 1 and digits:sub(1, -2) or "0") end })
                    else
                        table.insert(line, UI.btn{ text = "C", w = kw, h = kh, size = 34, dark = true,
                            cb = function() setDigits("0") end })
                    end
                end
                table.insert(pad, UI.hrow(line, gap))
            end
            -- fixed results area + keypad at the bottom
            local head = UI.vcol({ UI.vspace(12), rows[1], UI.vspace(12), rows[2], UI.vspace(14), rows[3] }, 0)
            local pad_h = 3 * kh + 2 * gap
            local area_h = bh - pad_h - 14
            local body = UI.vcol({ UI.fixed(head, inner, area_h), UI.vcol(pad, gap) }, 0)
            return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m, body }
        end,
    }
end

return WidgetContainer:extend{ name = "kt_numconv", is_doc_only = false }
