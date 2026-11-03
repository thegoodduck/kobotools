-- Capacitor Codes: Decode 3-digit capacitor codes (104 = 100 nF) and convert between pF, nF and µF
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.capcodes = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "capcodes", title = "Capacitor Codes", on_close = on_close, inputs = {
        { key = "code", label = "Code on the capacitor", default = "104", hint = "e.g. 104, 223J, 4R7" },
    }, compute = function(v)
        local c = tostring(v.code):upper():gsub("%s", "")
        local tolL = c:match("%d([A-Z])$")
        local digits = c:gsub("[A-Z]$", "")
        local pf
        if digits:find("R") then pf = tonumber((digits:gsub("R", ".")))
        elseif #digits == 3 then
            local mult = tonumber(digits:sub(3, 3))
            pf = tonumber(digits:sub(1, 2)) * (mult == 8 and 0.01 or (mult == 9 and 0.1 or 10 ^ mult))
        else pf = tonumber(digits) end
        if not pf then error("Can't read that code") end
        local TOL = { B = "±0.1 pF", C = "±0.25 pF", D = "±0.5 pF", F = "±1%", G = "±2%", J = "±5%", K = "±10%", M = "±20%", Z = "+80/−20%" }
        return {
            { "Capacitance", K.fmt(pf, 3) .. " pF" },
            { "In nF", K.fmt(pf / 1000, 4) .. " nF" },
            { "In µF", K.fmt(pf / 1e6, 6) .. " µF" },
            { "Tolerance", tolL and (TOL[tolL] or "?") or "(no letter)" },
            { "How it works", "First two digits are the value, the third is how many zeros to add, in picofarads. 104 = 10 + 0000 = 100 000 pF = 100 nF." },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_capcodes", is_doc_only = false }
