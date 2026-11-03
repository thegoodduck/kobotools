-- LED Resistor: Pick the series resistor for an LED: supply voltage, LED colour and current; nearest standard value
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ledcalc = function(on_close)
    local K = require("ktkit")
    local E12 = { 1.0, 1.2, 1.5, 1.8, 2.2, 2.7, 3.3, 3.9, 4.7, 5.6, 6.8, 8.2 }
    local VF = { Red = 2.0, Orange = 2.1, Yellow = 2.1, Green = 2.2, Blue = 3.2, White = 3.2, ["Infrared"] = 1.3, UV = 3.4 }
    K.calcApp{ app = "ledcalc", title = "LED Resistor", on_close = on_close, inputs = {
        { key = "vs", label = "Supply voltage (V)", default = 5, num = true },
        { key = "col", label = "LED colour", default = "Red", choices = { "Red", "Orange", "Yellow", "Green", "Blue", "White", "Infrared", "UV" } },
        { key = "ma", label = "Current (mA)", default = 15, num = true },
        { key = "n", label = "LEDs in series", default = 1, num = true },
    }, compute = function(v)
        local vf = VF[v.col] or 2
        local drop = v.vs - vf * math.max(1, v.n)
        if drop <= 0 then return { { "Problem", "The supply voltage is too low for " .. v.n .. " " .. v.col .. " LED(s) (" .. K.fmt(vf * v.n, 1) .. " V needed)." } } end
        local r = drop / (v.ma / 1000)
        local best
        for dec = 0, 6 do for _, e in ipairs(E12) do local val = e * 10 ^ dec; if val >= r and (not best or val < best) then best = val end end end
        local i = drop / best
        local function ohm(o) return o >= 1e6 and (K.fmt(o / 1e6, 2) .. " MΩ") or (o >= 1000 and (K.fmt(o / 1000, 2) .. " kΩ") or (K.fmt(o, 0) .. " Ω")) end
        return {
            { "Exact resistor", ohm(r) }, { "Nearest standard (E12, up)", ohm(best) }, { "Actual current", K.fmt(i * 1000, 1) .. " mA" },
            { "Resistor power", K.fmt(drop * i * 1000, 0) .. " mW" .. (drop * i > 0.125 and " — use a ½ W resistor" or (drop * i > 0.06 and " — ¼ W is fine" or " — 1/8 W is fine")) },
            { "LED forward voltage", K.fmt(vf, 1) .. " V each (typical)" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ledcalc", is_doc_only = false }
