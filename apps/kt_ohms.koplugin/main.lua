-- Ohm's Law: Voltage, current, resistance and power from any two values; LED resistor
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ohms = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "ohms", title = "Ohm's Law", on_close = on_close,
        inputs = { { key = "v", label = "Voltage V (0 = unknown)", default = 5, num = true }, { key = "i", label = "Current A (0 = unknown)", default = 0.02, num = true },
            { key = "r", label = "Resistance Ω (0 = unknown)", default = 0, num = true }, { key = "led", label = "LED forward voltage (for LED resistor)", default = 2.0, num = true } },
        compute = function(v)
            local V, I, R = v.v or 0, v.i or 0, v.r or 0
            if V > 0 and I > 0 then R = V / I elseif V > 0 and R > 0 then I = V / R elseif I > 0 and R > 0 then V = I * R
            else return "Enter any two of V, I, R" end
            local out = { { "Voltage", K.fmt(V) .. " V" }, { "Current", K.fmt(I * 1000) .. " mA" }, { "Resistance", K.fmt(R) .. " Ω" }, { "Power", K.fmt(V * I * 1000) .. " mW" } }
            if V > (v.led or 0) and I > 0 then
                local rl = (V - v.led) / I
                local e12 = { 1, 1.2, 1.5, 1.8, 2.2, 2.7, 3.3, 3.9, 4.7, 5.6, 6.8, 8.2 }
                local dec = 10 ^ math.floor(math.log10(rl))
                local pick = e12[#e12] * dec
                for _, e in ipairs(e12) do if e * dec >= rl then pick = e * dec; break end end
                out[#out + 1] = { "LED series resistor", K.fmt(rl, 1) .. " Ω → use " .. K.fmt(pick) .. " Ω (E12)" }
                out[#out + 1] = { "Resistor power", K.fmt((V - v.led) * I * 1000, 1) .. " mW" }
            end
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ohms", is_doc_only = false }
