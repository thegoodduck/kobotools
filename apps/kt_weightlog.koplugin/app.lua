-- Weight Log: Track body weight with trend chart and BMI

-- ENGINE START
-- Weights are stored in kg (entries from before the unit setting are kg too); the unit setting only
-- changes what is shown and typed. Height is stored in cm.
local LB = 2.20462262185 -- pounds in a kilogram
local function round1(x) return math.floor(x * 10 + 0.5) / 10 end
local function toUnit(kg, unit) -- kg -> number shown in the unit ("kg" / "lb")
    if type(kg) ~= "number" then return nil end
    if unit == "lb" then return round1(kg * LB) end
    return kg
end
local function fromUnit(v, unit) -- typed number in the unit -> kg
    if type(v) ~= "number" then return nil end
    if unit == "lb" then return v / LB end
    return v
end
local function bmi(kg, cm)
    if type(kg) ~= "number" or type(cm) ~= "number" or kg <= 0 or cm <= 0 then return nil end
    local m = cm / 100
    return kg / (m * m)
end
local function bmiClass(b)
    if not b then return nil end
    if b < 18.5 then return "underweight" elseif b < 25 then return "healthy" elseif b < 30 then return "overweight" end
    return "obese"
end
-- a typed height -> cm, or false for "clear it", or nil when it can't be read. In kg mode it is cm
-- ("175", or "1.75" metres); in lb mode inches ("69") or feet and inches ("5'9", "5 ft 9 in", "5'9\"").
-- A "cm", "m" or "in" after the number wins over the mode.
local function parseHeight(s, unit)
    s = tostring(s or ""):gsub(",", "."):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return false end
    local ft, inch = s:match("^(%d+)%s*'%s*([%d%.]*)%s*\"?$")
    if not ft then ft, inch = s:match("^(%d+)%s*ft%s*([%d%.]*)%s*i?n?$") end
    local cm
    if ft then
        if inch ~= "" and not tonumber(inch) then return nil end
        cm = (tonumber(ft) * 12 + (tonumber(inch) or 0)) * 2.54
    else
        local n, suf = s:match("^([%d%.]+)%s*(%a*)$")
        n = tonumber(n)
        if not n then return nil end
        suf = suf:lower()
        if suf == "cm" then cm = n
        elseif suf == "m" then cm = n * 100
        elseif suf == "in" or suf == "inch" or suf == "inches" then cm = n * 2.54
        elseif suf ~= "" then return nil
        elseif unit == "lb" then cm = n * 2.54
        else cm = n < 3 and n * 100 or n end
    end
    if cm < 50 or cm > 280 then return nil end
    return cm
end
local function fmtHeight(cm, unit)
    if type(cm) ~= "number" then return nil end
    if unit == "lb" then
        local inch = math.floor(cm / 2.54 + 0.5)
        return string.format("%d'%d\"", math.floor(inch / 12), inch % 12)
    end
    return string.format("%d cm", math.floor(cm + 0.5))
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    -- unit and height live in their own file: the records list keeps its own copy of state.lua
    local prefs = K.settings("weightlog", "prefs.lua")
    local unit = prefs:readSetting("unit") == "lb" and "lb" or "kg"
    local height = tonumber(prefs:readSetting("height_cm"))
    if height and (height < 50 or height > 280) then height = nil end
    local latest -- the newest entry's kg, for the form's default
    local function savePrefs() prefs:saveSetting("unit", unit); prefs:saveSetting("height_cm", height); prefs:flush() end
    local function kgOf(r) local v = rawget(r, "kg") return type(v) == "number" and v or K.num(v) or 0 end
    local function show(kg) return K.fmt(toUnit(kg, unit), 1) .. " " .. unit end
    -- the form's weight field "w" is the weight in the current unit and is never saved: reading it gives
    -- kg in the unit, typing into it sets kg. An edit that leaves the shown number as it was keeps the kg
    -- exactly (no drift from rounding to 0.1 lb).
    local VIEW = {
        __index = function(t, k) if k == "w" then return toUnit(kgOf(t), unit) end end,
        __newindex = function(t, k, v)
            if k == "w" then
                if type(v) == "number" and v ~= toUnit(kgOf(t), unit) then rawset(t, "kg", fromUnit(v, unit)) end
            else rawset(t, k, v) end
        end,
    }
    local function view(r)
        if type(r) == "table" and getmetatable(r) ~= VIEW then
            local w = rawget(r, "w") -- a new entry: the form set "w" before it had the view
            if w ~= nil then rawset(r, "w", nil); rawset(r, "kg", fromUnit(K.num(w) or 0, unit)) end
            setmetatable(r, VIEW)
        end
        return r
    end
    local wfield = { key = "w", label = "Weight (" .. unit .. ")", num = true,
        default = function() return toUnit(latest or 70, unit) end }
    local unitItem, heightItem = {}, {}
    local function labels()
        wfield.label = "Weight (" .. unit .. ")"
        unitItem.text = "Unit: " .. unit .. "  (tap for " .. (unit == "kg" and "lb" or "kg") .. ")"
        heightItem.text = height and ("Height: " .. fmtHeight(height, unit) .. "  (tap to change)") or "Height: not set (tap to add it for BMI)"
    end
    unitItem.fn = function(_, _, build) unit = unit == "kg" and "lb" or "kg"; savePrefs(); labels(); build() end
    heightItem.fn = function(_, _, build)
        local hint = unit == "lb" and "Height in feet and inches, like 5'9 (empty: none)" or "Height in cm, like 175 (empty: none)"
        local cur = height and (unit == "lb" and fmtHeight(height, unit):gsub("\"$", "") or tostring(math.floor(height + 0.5))) or ""
        K.input(hint, "", function(t)
            local cm = parseHeight(t, unit)
            if cm == nil then K.info("Can't read “" .. tostring(t) .. "” as a height. " .. hint, 5) return end
            height = cm or nil; savePrefs(); labels(); build()
        end, cur)
    end
    labels()
    K.records{ app = "weightlog", title = "Weight Log", noun = "weigh-in", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, wfield },
        text = function(r) view(r) return r.date end,
        mandatory = function(r) view(r) return show(kgOf(r)) end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        on_save = function(r) view(r) end,
        top = { unitItem, heightItem },
        summary = function(recs)
            if #recs == 0 then latest = nil return nil end
            local first, last = recs[#recs], recs[1]
            latest = kgOf(last)
            local b = bmi(kgOf(last), height)
            local d = toUnit(kgOf(last), unit) - toUnit(kgOf(first), unit)
            if b then -- shorter, so the line still fits the list's width
                return string.format("Now %s · BMI %.1f %s · %+.1f since %s ▸ chart", show(kgOf(last)), b, bmiClass(b), d, tostring(first.date))
            end
            return string.format("Now %s, change %+.1f since %s  (tap for chart)", show(kgOf(last)), d, tostring(first.date))
        end,
        on_summary = function(recs)
            local pts = {}
            for i = #recs, math.max(1, #recs - 29), -1 do pts[#pts + 1] = toUnit(kgOf(recs[i]), unit) end
            K.picture("Weight trend (" .. unit .. ")", K.C.teal, function(bb, x, y, w, h) K.lineChart(bb, x, y, w, h, pts, K.C.teal) end, nil)
        end,
    }
end
