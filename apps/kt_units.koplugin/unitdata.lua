-- Unit tables. factor = how many base units in one of this unit.
-- Temperature is special-cased (to/from Celsius).
return {
    { id = "length", name = "Length", base = "m", units = {
        { "Millimetre", "mm", 0.001 }, { "Centimetre", "cm", 0.01 }, { "Metre", "m", 1 }, { "Kilometre", "km", 1000 },
        { "Inch", "in", 0.0254 }, { "Foot", "ft", 0.3048 }, { "Yard", "yd", 0.9144 }, { "Mile", "mi", 1609.344 },
        { "Nautical mile", "nmi", 1852 } } },
    { id = "mass", name = "Mass", units = {
        { "Milligram", "mg", 1e-6 }, { "Gram", "g", 0.001 }, { "Kilogram", "kg", 1 }, { "Tonne", "t", 1000 },
        { "Ounce", "oz", 0.028349523125 }, { "Pound", "lb", 0.45359237 }, { "Stone", "st", 6.35029318 } } },
    { id = "temperature", name = "Temperature", special = "temp", units = {
        { "Celsius", "\u{b0}C" }, { "Fahrenheit", "\u{b0}F" }, { "Kelvin", "K" }, { "Rankine", "\u{b0}R" } } },
    { id = "volume", name = "Volume", units = {
        { "Millilitre", "mL", 0.001 }, { "Litre", "L", 1 }, { "Cubic metre", "m\u{b3}", 1000 },
        { "Teaspoon (US)", "tsp", 0.00492892159375 }, { "Tablespoon (US)", "tbsp", 0.01478676478125 },
        { "Fluid ounce (US)", "fl oz", 0.0295735295625 }, { "Cup (US)", "cup", 0.2365882365 },
        { "Pint (US)", "pt", 0.473176473 }, { "Quart (US)", "qt", 0.946352946 }, { "Gallon (US)", "gal", 3.785411784 },
        { "Gallon (UK)", "imp gal", 4.54609 } } },
    { id = "area", name = "Area", units = {
        { "Square millimetre", "mm\u{b2}", 1e-6 }, { "Square centimetre", "cm\u{b2}", 1e-4 }, { "Square metre", "m\u{b2}", 1 },
        { "Hectare", "ha", 10000 }, { "Square kilometre", "km\u{b2}", 1e6 }, { "Square inch", "in\u{b2}", 0.00064516 },
        { "Square foot", "ft\u{b2}", 0.09290304 }, { "Square yard", "yd\u{b2}", 0.83612736 },
        { "Acre", "ac", 4046.8564224 }, { "Square mile", "mi\u{b2}", 2589988.110336 } } },
    { id = "speed", name = "Speed", units = {
        { "Metre/second", "m/s", 1 }, { "Kilometre/hour", "km/h", 1 / 3.6 }, { "Mile/hour", "mph", 0.44704 },
        { "Knot", "kn", 1852 / 3600 }, { "Foot/second", "ft/s", 0.3048 }, { "Mach (sea level)", "Ma", 340.29 } } },
    { id = "time", name = "Time", units = {
        { "Millisecond", "ms", 0.001 }, { "Second", "s", 1 }, { "Minute", "min", 60 }, { "Hour", "h", 3600 },
        { "Day", "d", 86400 }, { "Week", "wk", 604800 }, { "Month (30.44 d)", "mo", 2629746 },
        { "Year (365.25 d)", "yr", 31557600 } } },
    { id = "data", name = "Data size", units = {
        { "Bit", "bit", 0.125 }, { "Byte", "B", 1 }, { "Kilobyte", "kB", 1e3 }, { "Megabyte", "MB", 1e6 },
        { "Gigabyte", "GB", 1e9 }, { "Terabyte", "TB", 1e12 }, { "Kibibyte", "KiB", 1024 },
        { "Mebibyte", "MiB", 1048576 }, { "Gibibyte", "GiB", 1073741824 }, { "Tebibyte", "TiB", 1099511627776 } } },
    { id = "energy", name = "Energy", units = {
        { "Joule", "J", 1 }, { "Kilojoule", "kJ", 1000 }, { "Calorie", "cal", 4.184 }, { "Kilocalorie", "kcal", 4184 },
        { "Watt-hour", "Wh", 3600 }, { "Kilowatt-hour", "kWh", 3.6e6 }, { "BTU", "BTU", 1055.05585262 },
        { "Foot-pound", "ft\u{b7}lbf", 1.3558179483314 }, { "Electronvolt", "eV", 1.602176634e-19 } } },
    { id = "pressure", name = "Pressure", units = {
        { "Pascal", "Pa", 1 }, { "Kilopascal", "kPa", 1000 }, { "Hectopascal / mbar", "hPa", 100 },
        { "Bar", "bar", 1e5 }, { "Atmosphere", "atm", 101325 }, { "PSI", "psi", 6894.757293168 },
        { "mm of mercury", "mmHg", 133.322387415 }, { "Inch of mercury", "inHg", 3386.389 },
        { "Torr", "Torr", 101325 / 760 } } },
}
