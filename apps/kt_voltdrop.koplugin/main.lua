-- Voltage Drop: Voltage drop and power loss in copper or aluminium wire, with the gauge you need
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.voltdrop = function(on_close)
    local K = require("ktkit")
    local AWG = { { 18, 0.823 }, { 16, 1.31 }, { 14, 2.08 }, { 12, 3.31 }, { 10, 5.26 }, { 8, 8.37 }, { 6, 13.3 }, { 4, 21.2 }, { 2, 33.6 }, { 1, 42.4 }, { 0, 53.5 } }
    K.calcApp{ app = "voltdrop", title = "Voltage Drop", on_close = on_close, inputs = {
        { key = "v", label = "Supply voltage (V)", default = 12, num = true },
        { key = "a", label = "Current (A)", default = 10, num = true },
        { key = "len", label = "One-way length (m)", default = 5, num = true },
        { key = "mm2", label = "Wire cross-section (mm²)", default = 2.5, num = true },
        { key = "metal", label = "Conductor", default = "Copper", choices = { "Copper", "Aluminium" } },
    }, compute = function(v)
        local rho = v.metal == "Copper" and 0.0172 or 0.0282
        local R = rho * 2 * v.len / v.mm2
        local drop = v.a * R
        local pct = drop / v.v * 100
        local awg = "thicker than 1/0"
        for _, g in ipairs(AWG) do if g[2] >= v.mm2 - 0.05 then awg = g[1] == 0 and "1/0" or tostring(g[1]); break end end
        -- smallest standard size for <= 3% drop
        local need
        for _, s in ipairs({ 0.75, 1, 1.5, 2.5, 4, 6, 10, 16, 25, 35, 50, 70, 95 }) do if v.a * rho * 2 * v.len / s / v.v * 100 <= 3 then need = s; break end end
        return {
            { "Voltage drop", K.fmt(drop, 3) .. " V (" .. K.fmt(pct, 2) .. "%)" .. (pct > 3 and " — too high" or " — OK") },
            { "Voltage at load", K.fmt(v.v - drop, 2) .. " V" },
            { "Power lost in wire", K.fmt(v.a * v.a * R, 2) .. " W" },
            { "Wire resistance (both ways)", K.fmt(R * 1000, 1) .. " mΩ" },
            { "Nearest AWG", awg .. " AWG" },
            { "For ≤ 3% drop use", need and (need .. " mm²") or "more than 95 mm²" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_voltdrop", is_doc_only = false }
