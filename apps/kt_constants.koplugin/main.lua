-- Physical Constants: SI prefixes and the key constants of physics and chemistry, with values and units
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.constants = function(on_close)
    local K = require("ktkit")
    K.reference("Physical Constants", {
        { name = "Constants", items = {
            { "Speed of light  c", "299 792 458 m/s (exact)", "c" }, { "Planck constant  h", "6.626 070 15 × 10⁻³⁴ J·s (exact)", "h" },
            { "Elementary charge  e", "1.602 176 634 × 10⁻¹⁹ C (exact)", "e" }, { "Boltzmann constant  k", "1.380 649 × 10⁻²³ J/K (exact)", "k" },
            { "Avogadro constant  N_A", "6.022 140 76 × 10²³ /mol (exact)", "N_A" }, { "Gravitational constant  G", "6.674 30 × 10⁻¹¹ m³/(kg·s²)", "G" },
            { "Standard gravity  g", "9.806 65 m/s² (exact, by definition)", "g" }, { "Gas constant  R", "8.314 462 618 J/(mol·K)", "R" },
            { "Electron mass", "9.109 383 7 × 10⁻³¹ kg", "mₑ" }, { "Proton mass", "1.672 621 9 × 10⁻²⁷ kg", "mₚ" },
            { "Vacuum permittivity  ε₀", "8.854 187 8 × 10⁻¹² F/m", "ε₀" }, { "Stefan–Boltzmann  σ", "5.670 374 × 10⁻⁸ W/(m²·K⁴)", "σ" },
            { "Absolute zero", "0 K = −273.15 °C = −459.67 °F", "" }, { "Astronomical unit", "149 597 870 700 m (exact)", "au" }, { "Light-year", "9.460 730 × 10¹⁵ m", "ly" } } },
        { name = "SI prefixes", items = {
            { "quetta Q", "10³⁰" }, { "ronna R", "10²⁷" }, { "yotta Y", "10²⁴" }, { "zetta Z", "10²¹" }, { "exa E", "10¹⁸" }, { "peta P", "10¹⁵" }, { "tera T", "10¹²" }, { "giga G", "10⁹" },
            { "mega M", "10⁶" }, { "kilo k", "10³" }, { "milli m", "10⁻³" }, { "micro µ", "10⁻⁶" }, { "nano n", "10⁻⁹" }, { "pico p", "10⁻¹²" }, { "femto f", "10⁻¹⁵" }, { "atto a", "10⁻¹⁸" } } },
    }, on_close, { mandatory = true, font_size = 30 })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_constants", is_doc_only = false }
