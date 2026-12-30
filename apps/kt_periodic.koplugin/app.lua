-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = {}
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

-- font sizes in real pixels (KOReader scales font sizes by DPI)
function K.fs(px)
    return px / (Screen:scaleBySize(100) / 100)
end

-- cached centered text drawing
local tcache = {}
function K.text(text, px, white, bold)
    local key = text .. "|" .. px .. "|" .. (white and 1 or 0) .. "|" .. (bold and 1 or 0)
    local tw = tcache[key]
    if not tw then
        tw = TextWidget:new{
            text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold,
            fgcolor = white and WHITE or BLACK,
        }
        tcache[key] = tw
    end
    return tw
end

function K.drawText(bb, text, px, x, y, w, h, white, bold)
    local tw = K.text(text, px, white, bold)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
end

-- thick line made from stamped squares
function K.line(bb, x1, y1, x2, y2, t, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local half = math.floor(t / 2)
    for i = 0, n, 2 do
        bb:paintRect(math.floor(x1 + dx * i / n) - half, math.floor(y1 + dy * i / n) - half, t, t, color)
    end
end

-- persistent settings (nil-safe)
function K.settings(app)
    local ok, res = pcall(function()
        local KT = package.loaded["kt_common"]
        local LuaSettings = require("luasettings")
        return LuaSettings:open(KT.dataDir(app) .. "/state.lua")
    end)
    if ok then return res end
    return nil
end

-- board widget: paint(self, bb, x, y); on_tap(self, x, y); on_hold(self, x, y)
function K.board(w, h, paint, on_tap, on_hold)
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.ges_events = {
        TapBoard = { GestureRange:new{ ges = "tap", range = function() return b.dimen end } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = function() return b.dimen end } },
    }
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        paint(self, bb, x, y)
    end
    function b:onTapBoard(_, ges)
        if on_tap then on_tap(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    function b:onHoldBoard(_, ges)
        if on_hold then on_hold(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    return b
end

-- status line
function K.status(w, h, px)
    local tw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px)), bold = true, max_width = w - 40 }
    local cc = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, tw }
    return {
        widget = cc,
        set = function(text) tw:setText(text) end,
    }
end

-- row of equally wide buttons. specs: { {text=, callback=, [invert=bool]}, ... }
function K.row(specs, total_w, h, gap, px)
    local n = #specs
    local bw = math.floor((total_w - gap * (n - 1)) / n)
    local hg = HorizontalGroup:new{}
    local btns = {}
    for i, sp in ipairs(specs) do
        local btn = Button:new{
            text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
            bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(6),
            text_font_size = K.fs(px or 32), text_font_bold = true,
            background = Blitbuffer.ColorRGB32(255, 221, 238, 0xFF),
            callback = sp.callback,
        }
        if sp.invert then btn.frame.invert = true end
        btns[i] = btn
        hg[#hg + 1] = btn
        if i < n then hg[#hg + 1] = HorizontalSpan:new{ width = gap } end
    end
    hg.buttons = btns
    return hg
end

function K.setBtn(btn, text, invert)
    btn:setText(text, btn.width)
    btn.frame.invert = invert and true or false
end

-- Build the full-screen app. o = { title, status, board, rows = {rowgroups}, on_close,
--   on_swipe = function(direction) }
-- layout constants are exposed via K.layout(nrows)
function K.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(100 * u)
    L.status = math.floor(84 * u)
    L.btn = math.floor(112 * u)
    L.gap = math.floor(16 * u)
    L.side = math.floor(36 * u)
    L.bottom = math.floor(24 * u)
    local avail = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    L.board = math.min(W - 2 * L.side, avail)
    return L
end

function K.root(L, o)
    local vg = VerticalGroup:new{ align = "center" }
    -- coloured title band (Kaleido colour screen)
    vg[#vg + 1] = FrameContainer:new{
        background = Blitbuffer.ColorRGB32(208, 48, 128, 0xFF), bordersize = 0, padding = 0, margin = 0,
        width = L.W, height = L.header,
        CenterContainer:new{
            dimen = Geom:new{ w = L.W, h = L.header },
            TextWidget:new{ text = o.title, face = Font:getFace("cfont", K.fs(62)), bold = true, fgcolor = Blitbuffer.COLOR_WHITE },
        },
    }
    vg[#vg + 1] = o.status.widget
    vg[#vg + 1] = o.board
    vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    for _, r in ipairs(o.rows) do
        vg[#vg + 1] = r
        vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    end
    local root = InputContainer:new{
        name = "kt_game", kt_header = L.header,
        covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = L.W, h = L.H },
        FrameContainer:new{
            background = WHITE, bordersize = 0, padding = 0, margin = 0,
            width = L.W, height = L.H,
            vg,
        },
    }
    root.key_events = { KTExit = { { "Back" } } }
    function root:onKTExit() self:exit() return true end
    function root:exit()
        UIManager:close(self)
        if o.on_close then o.on_close() end
    end
    if o.on_swipe then
        root.ges_events = {
            KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } },
        }
        function root:onKTSwipe(_, ges)
            o.on_swipe(ges.direction)
            return true
        end
    end
    local count = 0
    -- refresh the whole app; every 12th call (or force_full) does a flashing full refresh
    function root:refresh(force_full)
        count = count + 1
        if force_full or count % 12 == 0 then
            UIManager:setDirty(self, "full")
        else
            UIManager:setDirty(self, "ui")
        end
    end
    return root
end
-- ===== end kit =====

-- ===== Periodic Table =====
local TextBoxWidget = require("ui/widget/textboxwidget")
-- ENGINE START
-- One line per element, index = atomic number.
-- symbol|name|mass (standard atomic weight, or mass number if no stable isotope)|category|ground-state configuration|discovery year
local DATA = {
"H|Hydrogen|1.008|nm|1s1|1766",
"He|Helium|4.0026|ng|1s2|1868",
"Li|Lithium|6.94|al|[He] 2s1|1817",
"Be|Beryllium|9.0122|ae|[He] 2s2|1798",
"B|Boron|10.81|mm|[He] 2s2 2p1|1808",
"C|Carbon|12.011|nm|[He] 2s2 2p2|antiquity",
"N|Nitrogen|14.007|nm|[He] 2s2 2p3|1772",
"O|Oxygen|15.999|nm|[He] 2s2 2p4|1774",
"F|Fluorine|18.998|hl|[He] 2s2 2p5|1886",
"Ne|Neon|20.180|ng|[He] 2s2 2p6|1898",
"Na|Sodium|22.990|al|[Ne] 3s1|1807",
"Mg|Magnesium|24.305|ae|[Ne] 3s2|1755",
"Al|Aluminium|26.982|pm|[Ne] 3s2 3p1|1825",
"Si|Silicon|28.085|mm|[Ne] 3s2 3p2|1824",
"P|Phosphorus|30.974|nm|[Ne] 3s2 3p3|1669",
"S|Sulfur|32.06|nm|[Ne] 3s2 3p4|antiquity",
"Cl|Chlorine|35.45|hl|[Ne] 3s2 3p5|1774",
"Ar|Argon|39.948|ng|[Ne] 3s2 3p6|1894",
"K|Potassium|39.098|al|[Ar] 4s1|1807",
"Ca|Calcium|40.078|ae|[Ar] 4s2|1808",
"Sc|Scandium|44.956|tm|[Ar] 3d1 4s2|1879",
"Ti|Titanium|47.867|tm|[Ar] 3d2 4s2|1791",
"V|Vanadium|50.942|tm|[Ar] 3d3 4s2|1801",
"Cr|Chromium|51.996|tm|[Ar] 3d5 4s1|1797",
"Mn|Manganese|54.938|tm|[Ar] 3d5 4s2|1774",
"Fe|Iron|55.845|tm|[Ar] 3d6 4s2|antiquity",
"Co|Cobalt|58.933|tm|[Ar] 3d7 4s2|1735",
"Ni|Nickel|58.693|tm|[Ar] 3d8 4s2|1751",
"Cu|Copper|63.546|tm|[Ar] 3d10 4s1|antiquity",
"Zn|Zinc|65.38|tm|[Ar] 3d10 4s2|1746",
"Ga|Gallium|69.723|pm|[Ar] 3d10 4s2 4p1|1875",
"Ge|Germanium|72.630|mm|[Ar] 3d10 4s2 4p2|1886",
"As|Arsenic|74.922|mm|[Ar] 3d10 4s2 4p3|c. 1250",
"Se|Selenium|78.971|nm|[Ar] 3d10 4s2 4p4|1817",
"Br|Bromine|79.904|hl|[Ar] 3d10 4s2 4p5|1826",
"Kr|Krypton|83.798|ng|[Ar] 3d10 4s2 4p6|1898",
"Rb|Rubidium|85.468|al|[Kr] 5s1|1861",
"Sr|Strontium|87.62|ae|[Kr] 5s2|1790",
"Y|Yttrium|88.906|tm|[Kr] 4d1 5s2|1794",
"Zr|Zirconium|91.224|tm|[Kr] 4d2 5s2|1789",
"Nb|Niobium|92.906|tm|[Kr] 4d4 5s1|1801",
"Mo|Molybdenum|95.95|tm|[Kr] 4d5 5s1|1778",
"Tc|Technetium|98|tm|[Kr] 4d5 5s2|1937",
"Ru|Ruthenium|101.07|tm|[Kr] 4d7 5s1|1844",
"Rh|Rhodium|102.91|tm|[Kr] 4d8 5s1|1803",
"Pd|Palladium|106.42|tm|[Kr] 4d10|1803",
"Ag|Silver|107.87|tm|[Kr] 4d10 5s1|antiquity",
"Cd|Cadmium|112.41|tm|[Kr] 4d10 5s2|1817",
"In|Indium|114.82|pm|[Kr] 4d10 5s2 5p1|1863",
"Sn|Tin|118.71|pm|[Kr] 4d10 5s2 5p2|antiquity",
"Sb|Antimony|121.76|mm|[Kr] 4d10 5s2 5p3|antiquity",
"Te|Tellurium|127.60|mm|[Kr] 4d10 5s2 5p4|1782",
"I|Iodine|126.90|hl|[Kr] 4d10 5s2 5p5|1811",
"Xe|Xenon|131.29|ng|[Kr] 4d10 5s2 5p6|1898",
"Cs|Caesium|132.91|al|[Xe] 6s1|1860",
"Ba|Barium|137.33|ae|[Xe] 6s2|1808",
"La|Lanthanum|138.91|ln|[Xe] 5d1 6s2|1839",
"Ce|Cerium|140.12|ln|[Xe] 4f1 5d1 6s2|1803",
"Pr|Praseodymium|140.91|ln|[Xe] 4f3 6s2|1885",
"Nd|Neodymium|144.24|ln|[Xe] 4f4 6s2|1885",
"Pm|Promethium|145|ln|[Xe] 4f5 6s2|1945",
"Sm|Samarium|150.36|ln|[Xe] 4f6 6s2|1879",
"Eu|Europium|151.96|ln|[Xe] 4f7 6s2|1901",
"Gd|Gadolinium|157.25|ln|[Xe] 4f7 5d1 6s2|1880",
"Tb|Terbium|158.93|ln|[Xe] 4f9 6s2|1843",
"Dy|Dysprosium|162.50|ln|[Xe] 4f10 6s2|1886",
"Ho|Holmium|164.93|ln|[Xe] 4f11 6s2|1878",
"Er|Erbium|167.26|ln|[Xe] 4f12 6s2|1843",
"Tm|Thulium|168.93|ln|[Xe] 4f13 6s2|1879",
"Yb|Ytterbium|173.05|ln|[Xe] 4f14 6s2|1878",
"Lu|Lutetium|174.97|ln|[Xe] 4f14 5d1 6s2|1907",
"Hf|Hafnium|178.49|tm|[Xe] 4f14 5d2 6s2|1923",
"Ta|Tantalum|180.95|tm|[Xe] 4f14 5d3 6s2|1802",
"W|Tungsten|183.84|tm|[Xe] 4f14 5d4 6s2|1783",
"Re|Rhenium|186.21|tm|[Xe] 4f14 5d5 6s2|1925",
"Os|Osmium|190.23|tm|[Xe] 4f14 5d6 6s2|1803",
"Ir|Iridium|192.22|tm|[Xe] 4f14 5d7 6s2|1803",
"Pt|Platinum|195.08|tm|[Xe] 4f14 5d9 6s1|1735",
"Au|Gold|196.97|tm|[Xe] 4f14 5d10 6s1|antiquity",
"Hg|Mercury|200.59|tm|[Xe] 4f14 5d10 6s2|antiquity",
"Tl|Thallium|204.38|pm|[Xe] 4f14 5d10 6s2 6p1|1861",
"Pb|Lead|207.2|pm|[Xe] 4f14 5d10 6s2 6p2|antiquity",
"Bi|Bismuth|208.98|pm|[Xe] 4f14 5d10 6s2 6p3|1753",
"Po|Polonium|209|pm|[Xe] 4f14 5d10 6s2 6p4|1898",
"At|Astatine|210|hl|[Xe] 4f14 5d10 6s2 6p5|1940",
"Rn|Radon|222|ng|[Xe] 4f14 5d10 6s2 6p6|1900",
"Fr|Francium|223|al|[Rn] 7s1|1939",
"Ra|Radium|226|ae|[Rn] 7s2|1898",
"Ac|Actinium|227|ac|[Rn] 6d1 7s2|1899",
"Th|Thorium|232.04|ac|[Rn] 6d2 7s2|1829",
"Pa|Protactinium|231.04|ac|[Rn] 5f2 6d1 7s2|1913",
"U|Uranium|238.03|ac|[Rn] 5f3 6d1 7s2|1789",
"Np|Neptunium|237|ac|[Rn] 5f4 6d1 7s2|1940",
"Pu|Plutonium|244|ac|[Rn] 5f6 7s2|1940",
"Am|Americium|243|ac|[Rn] 5f7 7s2|1944",
"Cm|Curium|247|ac|[Rn] 5f7 6d1 7s2|1944",
"Bk|Berkelium|247|ac|[Rn] 5f9 7s2|1949",
"Cf|Californium|251|ac|[Rn] 5f10 7s2|1950",
"Es|Einsteinium|252|ac|[Rn] 5f11 7s2|1952",
"Fm|Fermium|257|ac|[Rn] 5f12 7s2|1952",
"Md|Mendelevium|258|ac|[Rn] 5f13 7s2|1955",
"No|Nobelium|259|ac|[Rn] 5f14 7s2|1958",
"Lr|Lawrencium|266|ac|[Rn] 5f14 7s2 7p1|1961",
"Rf|Rutherfordium|267|tm|[Rn] 5f14 6d2 7s2|1964",
"Db|Dubnium|268|tm|[Rn] 5f14 6d3 7s2|1968",
"Sg|Seaborgium|269|tm|[Rn] 5f14 6d4 7s2|1974",
"Bh|Bohrium|270|tm|[Rn] 5f14 6d5 7s2|1981",
"Hs|Hassium|269|tm|[Rn] 5f14 6d6 7s2|1984",
"Mt|Meitnerium|278|tm|[Rn] 5f14 6d7 7s2|1982",
"Ds|Darmstadtium|281|tm|[Rn] 5f14 6d8 7s2|1994",
"Rg|Roentgenium|282|tm|[Rn] 5f14 6d9 7s2|1994",
"Cn|Copernicium|285|tm|[Rn] 5f14 6d10 7s2|1996",
"Nh|Nihonium|286|pm|[Rn] 5f14 6d10 7s2 7p1|2003",
"Fl|Flerovium|289|pm|[Rn] 5f14 6d10 7s2 7p2|1998",
"Mc|Moscovium|290|pm|[Rn] 5f14 6d10 7s2 7p3|2003",
"Lv|Livermorium|293|pm|[Rn] 5f14 6d10 7s2 7p4|2000",
"Ts|Tennessine|294|hl|[Rn] 5f14 6d10 7s2 7p5|2010",
"Og|Oganesson|294|ng|[Rn] 5f14 6d10 7s2 7p6|2002",
}

-- Periodic table position: returns period, grid column (1..18), grid row
-- (1..7 main table, 8 = lanthanides, 9 = actinides).
local function period_of(z)
    if z <= 2 then return 1 elseif z <= 10 then return 2 elseif z <= 18 then return 3
    elseif z <= 36 then return 4 elseif z <= 54 then return 5 elseif z <= 86 then return 6 end
    return 7
end

local function place(z)
    if z >= 58 and z <= 71 then return 6, 4 + (z - 58), 8 end
    if z >= 90 and z <= 103 then return 7, 4 + (z - 90), 9 end
    local p = period_of(z)
    local col
    if p == 1 then
        col = (z == 1) and 1 or 18
    elseif p == 2 or p == 3 then
        local o = z - ((p == 2) and 3 or 11)
        col = (o < 2) and (o + 1) or (o + 11)
    elseif p == 4 or p == 5 then
        col = z - ((p == 4) and 19 or 37) + 1
    elseif p == 6 then
        if z == 57 then col = 3 elseif z <= 56 then col = z - 54 else col = z - 68 end
    else
        if z <= 88 then col = z - 86 elseif z == 89 then col = 3 else col = z - 100 end
    end
    return p, col, p
end

local EL = {}
for z, line in ipairs(DATA) do
    local sym, name, mass, cat, conf, year = line:match("^([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)|([^|]+)$")
    local p, col, row = place(z)
    EL[z] = { z = z, sym = sym, name = name, mass = mass, cat = cat, conf = conf, year = year,
        period = p, col = col, row = row }
end
local NEL = #DATA
-- ENGINE END

-- category: fill colour, text colour (white on dark fills), label
local CATS = {
    al = { name = "Alkali metal", fill = Blitbuffer.COLOR_GRAY_3, white = false, rgb = { 250, 120, 120 } },
    ae = { name = "Alkaline earth metal", fill = Blitbuffer.COLOR_GRAY_3, white = false, rgb = { 250, 190, 110 } },
    tm = { name = "Transition metal", fill = Blitbuffer.COLOR_GRAY_9, white = false, rgb = { 250, 205, 205 } },
    pm = { name = "Post-transition metal", fill = Blitbuffer.COLOR_GRAY_B, white = false, rgb = { 190, 215, 190 } },
    mm = { name = "Metalloid", fill = Blitbuffer.COLOR_GRAY_D, white = false, rgb = { 140, 210, 200 } },
    nm = { name = "Nonmetal", fill = Blitbuffer.COLOR_WHITE, white = false, rgb = { 200, 240, 140 } },
    hl = { name = "Halogen", fill = Blitbuffer.COLOR_GRAY_E, white = false, rgb = { 250, 240, 110 } },
    ng = { name = "Noble gas", fill = Blitbuffer.COLOR_GRAY_E, white = false, rgb = { 160, 200, 250 } },
    ln = { name = "Lanthanide", fill = Blitbuffer.COLOR_GRAY_5, white = false, rgb = { 250, 170, 230 } },
    ac = { name = "Actinide", fill = Blitbuffer.COLOR_GRAY_5, white = false, rgb = { 215, 170, 250 } },
}
-- paint a category swatch in colour when the screen buffer supports RGB
local function catRect(bb, x, y, w, h, c)
    if c.rgb and bb.paintRectRGB32 then bb:paintRectRGB32(x, y, w, h, Blitbuffer.ColorRGB32(c.rgb[1], c.rgb[2], c.rgb[3], 0xFF))
    else bb:paintRect(x, y, w, h, c.fill) end
end

local function groupLabel(e)
    if e.row == 8 then return "f-block (lanthanide)" end
    if e.row == 9 then return "f-block (actinide)" end
    return "group " .. e.col
end

local function boardH(L, nrows)
    return L.H - L.header - L.status - L.gap - nrows * (L.btn + L.gap) - L.bottom
end

local function indent(r, side)
    return HorizontalGroup:new{ HorizontalSpan:new{ width = side }, r }
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    local L = K.layout(1)
    local W = L.W
    local pad = math.floor(8 * L.u)
    local CW = math.floor((W - 2 * pad) / 18)
    local CH = math.floor(CW * 1.5)
    local GAP = math.floor(CH * 0.35)
    local gridH = 9 * CH + GAP
    local bw = 18 * CW
    local cur

    local function rowY(row)
        if row <= 7 then return (row - 1) * CH end
        return (row - 1) * CH + GAP
    end

    local function show(root)
        if cur and cur ~= root then UIManager:close(cur) end
        cur = root
        UIManager:show(root)
        root:refresh(true)
    end

    local function quit()
        if cur then UIManager:close(cur) end
        cur = nil
        on_close()
    end

    local showTable, showDetail

    -- ---- table view ----
    local function paintTable(self, bb, x, y)
        for z = 1, NEL do
            local e = EL[z]
            local cx, cy = x + (e.col - 1) * CW, y + rowY(e.row)
            local c = CATS[e.cat]
            catRect(bb, cx + 2, cy + 2, CW - 4, CH - 4, c)
            bb:paintBorder(cx + 2, cy + 2, CW - 4, CH - 4, 2, Blitbuffer.COLOR_GRAY_5)
            K.text(tostring(z), 15, c.white, false):paintTo(bb, cx + 6, cy + 4)
            local px = (#e.sym <= 2) and 34 or 26
            K.drawText(bb, e.sym, px, cx + 2, cy + 2, CW - 4, CH - 4, c.white, true)
        end
        -- placeholders for the f-block rows in the main table
        for _, ph in ipairs({ { 8, "58-71" }, { 9, "90-103" } }) do -- La 57 and Ac 89 sit in group 3 above
            local cx, cy = x + 2 * CW, y + rowY(ph[1])
            K.drawText(bb, ph[2], 15, cx, cy, CW, CH, false, false)
        end
        -- legend
        local ly = y + gridH + math.floor(30 * L.u)
        local items = {
            { "Alkali / alkaline earth", "al" }, { "Transition metal", "tm" }, { "Post-transition / metalloid", "pm" },
            { "Nonmetal / halogen / noble gas", "nm" }, { "Lanthanide / actinide", "ln" },
        }
        local colW = math.floor(bw / 2)
        local sw = math.floor(28 * L.u)
        for i, it in ipairs(items) do
            local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
            local lx = x + col * colW
            local ry = ly + row * math.floor(50 * L.u)
            local c = CATS[it[2]]
            catRect(bb, lx + 4, ry + 4, sw, sw, c)
            bb:paintBorder(lx + 4, ry + 4, sw, sw, 2, Blitbuffer.COLOR_BLACK)
            local tw = K.text(it[1], 22, false, false)
            local s = tw:getSize()
            tw:paintTo(bb, lx + sw + 14, ry + math.floor((sw - s.h) / 2) + 4)
        end
    end

    local function hit(bx, by)
        for z = 1, NEL do
            local e = EL[z]
            local cx, cy = (e.col - 1) * CW, rowY(e.row)
            if bx >= cx and bx < cx + CW and by >= cy and by < cy + CH then return z end
        end
        return nil
    end

    local board = K.board(bw, boardH(L, 1), paintTable, function(_, bx, by)
        local z = hit(bx, by)
        if z then showDetail(z) end
    end)

    showTable = function()
        local status = K.status(W, L.status, 34)
        status.set("118 elements - tap one for details")
        local root
        root = K.root(L, {
            title = "Periodic Table", status = status, board = board,
            rows = { indent(K.row({ { text = "Exit", callback = function() root:exit() end } },
                W - 2 * L.side, L.btn, L.gap, 34), L.side) },
            on_close = on_close,
        })
        show(root)
    end

    -- ---- detail view ----
    showDetail = function(z)
        local e = EL[z]
        local c = CATS[e.cat]
        local status = K.status(W, L.status, 34)
        status.set(string.format("Element %d of %d", z, NEL))
        local side = L.side
        local boxS = math.floor(230 * L.u)
        local px = (#e.sym <= 2) and 130 or 100
        local box = FrameContainer:new{
            background = c.fill, bordersize = math.floor(3 * L.u), padding = 0, margin = 0,
            width = boxS, height = boxS,
            CenterContainer:new{
                dimen = Geom:new{ w = boxS - 6, h = boxS - 6 },
                TextWidget:new{ text = e.sym, face = Font:getFace("cfont", K.fs(px)), bold = true,
                    fgcolor = c.white and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK },
            },
        }
        local colW = W - 2 * side - boxS - math.floor(30 * L.u)
        local info = VerticalGroup:new{ align = "left" }
        info[#info + 1] = TextWidget:new{ text = e.name, face = Font:getFace("cfont", K.fs(64)), bold = true, max_width = colW }
        info[#info + 1] = VerticalSpan:new{ width = math.floor(10 * L.u) }
        info[#info + 1] = TextWidget:new{ text = "Atomic number " .. z, face = Font:getFace("cfont", K.fs(36)), max_width = colW }
        info[#info + 1] = TextWidget:new{ text = "Atomic mass " .. e.mass, face = Font:getFace("cfont", K.fs(36)), max_width = colW }
        info[#info + 1] = TextWidget:new{ text = c.name, face = Font:getFace("cfont", K.fs(36)), max_width = colW }

        local body = VerticalGroup:new{ align = "left" }
        body[#body + 1] = HorizontalGroup:new{
            HorizontalSpan:new{ width = side }, box,
            HorizontalSpan:new{ width = math.floor(30 * L.u) }, info,
        }
        body[#body + 1] = VerticalSpan:new{ width = math.floor(40 * L.u) }
        local lines = {
            "Period " .. e.period .. "   |   " .. groupLabel(e),
            "Electron configuration:  " .. e.conf .. ((z >= 104) and "  (predicted)" or ""),
            "Discovered:  " .. e.year,
        }
        for _, t in ipairs(lines) do
            body[#body + 1] = indent(TextBoxWidget:new{
                text = t, face = Font:getFace("cfont", K.fs(36)), width = W - 2 * side,
            }, side)
            body[#body + 1] = VerticalSpan:new{ width = math.floor(18 * L.u) }
        end

        local function go(nz)
            showDetail(nz)
        end
        local root
        root = K.root(L, {
            title = "Periodic Table", status = status, board = body,
            rows = {
                indent(K.row({
                    { text = "< Prev", callback = function() go(z > 1 and z - 1 or NEL) end },
                    { text = "Table", callback = function() showTable() end },
                    { text = "Next >", callback = function() go(z < NEL and z + 1 or 1) end },
                }, W - 2 * side, L.btn, L.gap, 34), side),
                indent(K.row({ { text = "Exit", callback = quit } }, W - 2 * side, L.btn, L.gap, 34), side),
            },
            on_close = function() showTable() end, -- hardware Back returns to the table
        })
        show(root)
    end

    showTable()
end

return __kt_app
