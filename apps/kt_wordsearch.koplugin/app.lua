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
            background = Blitbuffer.ColorRGB32(238, 224, 255, 0xFF),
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
        background = Blitbuffer.ColorRGB32(128, 48, 192, 0xFF), bordersize = 0, padding = 0, margin = 0,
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

-- ===== Word Search =====
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local InfoMessage = require("ui/widget/infomessage")
local N = 12 -- grid is N x N
local NWORDS = 10

local THEMES = {
    { key = "animals", label = "Animals", words = {
        "CAT", "DOG", "HORSE", "COW", "SHEEP", "GOAT", "PIG", "DUCK", "GOOSE", "RABBIT",
        "MOUSE", "LION", "TIGER", "BEAR", "WOLF", "FOX", "DEER", "MOOSE", "ZEBRA", "GIRAFFE",
        "CAMEL", "LLAMA", "YAK", "BISON", "KOALA", "PANDA", "OTTER", "BEAVER", "BADGER", "FERRET",
        "HAMSTER", "GORILLA", "MONKEY", "BABOON", "LEOPARD", "CHEETAH", "JAGUAR", "HYENA", "JACKAL", "WALRUS",
        "DOLPHIN", "WHALE", "SHARK", "EAGLE", "FALCON", "OWL", "RAVEN", "PARROT", "PENGUIN", "OSTRICH",
        "PELICAN", "PIGEON", "LIZARD", "GECKO", "IGUANA", "TURTLE", "COBRA", "PYTHON", "FROG", "OCTOPUS",
        "BEETLE", "BUTTERFLY", "HEDGEHOG", "SQUIRREL", "PORCUPINE", "CHIMPANZEE", "KANGAROO", "HIPPO", "RHINO", "CROCODILE",
    } },
    { key = "countries", label = "Countries", words = {
        "JAPAN", "BRAZIL", "CANADA", "FRANCE", "GERMANY", "ITALY", "SPAIN", "PORTUGAL", "NORWAY", "SWEDEN",
        "FINLAND", "DENMARK", "ICELAND", "IRELAND", "POLAND", "HUNGARY", "AUSTRIA", "GREECE", "TURKEY", "EGYPT",
        "KENYA", "NIGERIA", "GHANA", "MOROCCO", "ALGERIA", "LIBYA", "SUDAN", "ETHIOPIA", "SOMALIA", "TANZANIA",
        "UGANDA", "ANGOLA", "ZAMBIA", "NAMIBIA", "MEXICO", "CUBA", "PERU", "CHILE", "BOLIVIA", "ECUADOR",
        "COLOMBIA", "URUGUAY", "PARAGUAY", "INDIA", "CHINA", "NEPAL", "BHUTAN", "VIETNAM", "THAILAND", "LAOS",
        "CAMBODIA", "MALAYSIA", "INDONESIA", "AUSTRALIA", "ZIMBABWE", "MONGOLIA", "PAKISTAN", "AFGHANISTAN", "JORDAN", "RUSSIA",
        "UKRAINE", "BELARUS", "ROMANIA", "BULGARIA", "CROATIA", "SERBIA", "ALBANIA", "ESTONIA", "LATVIA", "LITHUANIA",
    } },
    { key = "food", label = "Food", words = {
        "PIZZA", "BREAD", "CHEESE", "BUTTER", "YOGURT", "PASTA", "NOODLE", "RICE", "SOUP", "SALAD",
        "BURGER", "TACO", "SUSHI", "CURRY", "OMELET", "PANCAKE", "WAFFLE", "MUFFIN", "COOKIE", "DONUT",
        "BISCUIT", "CAKE", "PIE", "PUDDING", "APPLE", "BANANA", "CHERRY", "GRAPE", "LEMON", "MANGO",
        "MELON", "ORANGE", "PEACH", "PEAR", "PLUM", "BERRY", "CARROT", "POTATO", "ONION", "GARLIC",
        "PEPPER", "TOMATO", "CABBAGE", "SPINACH", "BROCCOLI", "LETTUCE", "CELERY", "RADISH", "TURNIP", "ALMOND",
        "WALNUT", "PEANUT", "HONEY", "SUGAR", "PICKLE", "BACON", "SAUSAGE", "CHICKEN", "CHOCOLATE", "PRETZEL",
    } },
    { key = "space", label = "Space", words = {
        "PLANET", "COMET", "METEOR", "GALAXY", "NEBULA", "ORBIT", "ROCKET", "ASTEROID", "SATELLITE", "TELESCOPE",
        "ASTRONAUT", "ECLIPSE", "COSMOS", "JUPITER", "SATURN", "NEPTUNE", "MERCURY", "VENUS", "URANUS", "PLUTO",
        "MARS", "EARTH", "MOON", "SOLAR", "STAR", "QUASAR", "PULSAR", "SUPERNOVA", "GRAVITY", "VACUUM",
        "LAUNCH", "SHUTTLE", "STATION", "LANDER", "ROVER", "PROBE", "NOVA", "APOLLO", "COSMONAUT", "HORIZON",
        "ZENITH", "AURORA", "CORONA", "PHOTON", "NEUTRON", "PROTON", "ELECTRON", "ATOM", "DUST", "METEORITE",
    } },
}

local DIRS = { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { -1, -1 }, { -1, 1 } }

local function blankGrid()
    local g = {}
    for r = 1, N do
        g[r] = {}
        for c = 1, N do g[r][c] = "" end
    end
    return g
end

-- place one word on a random straight line; letters may only overlap matching letters
local function tryPlace(grid, word)
    local len = #word
    for _ = 1, 400 do
        local d = DIRS[math.random(#DIRS)]
        local r, c = math.random(N), math.random(N)
        local er, ec = r + d[1] * (len - 1), c + d[2] * (len - 1)
        if er >= 1 and er <= N and ec >= 1 and ec <= N then
            local ok = true
            for k = 1, len do
                local cur = grid[r + d[1] * (k - 1)][c + d[2] * (k - 1)]
                if cur ~= "" and cur ~= word:sub(k, k) then ok = false; break end
            end
            if ok then
                for k = 1, len do
                    grid[r + d[1] * (k - 1)][c + d[2] * (k - 1)] = word:sub(k, k)
                end
                return true
            end
        end
    end
    return false
end

-- returns grid (fully filled) and the list of hidden words
local function generate(theme)
    while true do
        local pool = {}
        for i, w in ipairs(theme.words) do pool[i] = w end
        local grid, chosen = nil, {}
        for _ = 1, 60 do
            grid = blankGrid()
            chosen = {}
            local tries = 0
            while #chosen < NWORDS and #pool > 0 do
                local i = math.random(#pool)
                local w = table.remove(pool, i)
                if #w <= N then
                    tries = tries + 1
                    if tryPlace(grid, w) then chosen[#chosen + 1] = w end
                end
            end
            if #chosen == NWORDS then break end
            pool = {}
            for i, w in ipairs(theme.words) do pool[i] = w end
        end
        if #chosen == NWORDS then
            local letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
            for r = 1, N do
                for c = 1, N do
                    if grid[r][c] == "" then
                        local k = math.random(#letters)
                        grid[r][c] = letters:sub(k, k)
                    end
                end
            end
            return grid, chosen
        end
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local L = K.layout(2)
    local status = K.status(L.W, L.status, 38)
    local root, themeRow
    local BS = 696                       -- square grid size
    local CS = math.floor(BS / N)        -- cell size
    local OX = math.floor((L.W - N * CS) / 2)
    local LISTH = L.board - BS - L.gap   -- room for the word list
    local theme = THEMES[1]
    local grid, words, found, foundCells, sel

    local function countFound()
        local n = 0
        for _, w in ipairs(words) do if w.found then n = n + 1 end end
        return n
    end

    -- the puzzle in progress is kept in game.lua, so closing the app loses nothing
    local gst = K.settings and K.settings("wordsearch")
    local function themeIndex() for i, t in ipairs(THEMES) do if t == theme then return i end end return 1 end
    local function updateStatus()
        local nf = countFound()
        if nf == NWORDS then
            status.set("All " .. NWORDS .. " words found! Tap New for another")
        else
            status.set(string.format("%s   Found %d / %d", theme.label, nf, NWORDS))
        end
        if gst and grid then
            pcall(function()
                if nf == NWORDS then gst:delSetting("game")
                else gst:saveSetting("game", { theme = themeIndex(), grid = grid, words = words, foundCells = foundCells }) end
                gst:flush()
            end)
        end
    end

    local function markTheme()
        for i, t in ipairs(THEMES) do K.setBtn(themeRow.buttons[i], t.label, t == theme) end
    end

    local function newPuzzle()
        grid, found = nil, nil
        local g, chosen = generate(theme)
        grid = g
        words = {}
        for i, w in ipairs(chosen) do words[i] = { text = w, found = false } end
        foundCells, sel = {}, nil
        updateStatus()
        markTheme()
    end

    local function paintGrid(self, bb, x, y)
        bb:paintRect(x, y, L.W, BS, WHITE)
        local ox, oy = x + OX, y
        for r = 1, N do
            for c = 1, N do
                local cx, cy = ox + (c - 1) * CS, oy + (r - 1) * CS
                local isSel = sel and sel.r == r and sel.c == c
                local bg = WHITE
                if isSel then bg = Blitbuffer.COLOR_GRAY_7
                elseif foundCells[r * 100 + c] then bg = Blitbuffer.COLOR_GRAY_D end
                local KK = package.loaded["ktkit"]
                if KK and isSel then KK.fill(bb, cx + 2, cy + 2, CS - 4, CS - 4, KK.C.yellow)
                elseif KK and foundCells[r * 100 + c] then KK.fill(bb, cx + 2, cy + 2, CS - 4, CS - 4, KK.LSEQ[(foundCells[r * 100 + c] == true and 3 or 3)])
                elseif bg ~= WHITE then bb:paintRect(cx + 2, cy + 2, CS - 4, CS - 4, bg) end
                bb:paintBorder(cx, cy, CS, CS, 1, Blitbuffer.COLOR_GRAY_9)
                K.drawText(bb, grid[r][c], 44, cx, cy, CS, CS, isSel)
            end
        end
    end

    local function paintList(self, bb, x, y)
        bb:paintRect(x, y, L.W, LISTH, WHITE)
        local colW = math.floor(L.W / 2)
        local rowH = math.floor(LISTH / 5)
        for i, w in ipairs(words) do
            local col, row = math.floor((i - 1) / 5), (i - 1) % 5
            local tw = K.text(w.text, 40, false, false)
            local s = tw:getSize()
            local tx = x + col * colW + 60
            local ty = y + row * rowH + math.floor((rowH - s.h) / 2)
            tw:paintTo(bb, tx, ty)
            if w.found then
                bb:paintRect(tx - 8, ty + math.floor(s.h / 2) - 2, s.w + 16, 4, BLACK)
            end
        end
    end

    -- the two taps that select a word: first letter, then last letter
    local function attempt(a, b)
        local dr, dc = b.r - a.r, b.c - a.c
        if not (dr == 0 or dc == 0 or math.abs(dr) == math.abs(dc)) then
            return "line"
        end
        local len = math.max(math.abs(dr), math.abs(dc)) + 1
        local sr = dr == 0 and 0 or (dr > 0 and 1 or -1)
        local sc = dc == 0 and 0 or (dc > 0 and 1 or -1)
        local s = {}
        for k = 0, len - 1 do s[#s + 1] = grid[a.r + sr * k][a.c + sc * k] end
        local str = table.concat(s)
        local rev = str:reverse()
        for _, w in ipairs(words) do
            if w.text == str or w.text == rev then
                if w.found then return "dup" end
                w.found = true
                for k = 0, len - 1 do
                    foundCells[(a.r + sr * k) * 100 + (a.c + sc * k)] = true
                end
                return "found", w.text
            end
        end
        return "miss"
    end

    local function onGridTap(_, bx, by)
        local c = math.floor((bx - OX) / CS) + 1
        local r = math.floor(by / CS) + 1
        if c < 1 or c > N or r < 1 or r > N then return end
        if sel == nil then
            sel = { r = r, c = c }
            updateStatus()
        elseif sel.r == r and sel.c == c then
            sel = nil
            updateStatus()
        else
            local res = attempt(sel, { r = r, c = c })
            if res == "found" then
                sel = nil
                updateStatus()
                root:refresh()
                if countFound() == NWORDS then
                    UIManager:show(InfoMessage:new{ text = "You found all " .. NWORDS .. " words!", timeout = 4 })
                end
                return
            elseif res == "line" then
                sel = { r = r, c = c }
                status.set("Pick a straight line: row, column or diagonal")
            else
                sel = nil
                status.set(res == "dup" and "Already found that word" or "Not a hidden word")
            end
        end
        root:refresh()
    end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local rowW = L.W - 2 * L.side
    local gridBoard = K.board(L.W, BS, paintGrid, onGridTap)
    local listBoard = K.board(L.W, LISTH, paintList, nil)

    local function setTheme(t)
        return function()
            theme = t
            newPuzzle()
            root:refresh(true)
        end
    end
    themeRow = K.row({
        { text = THEMES[1].label, callback = setTheme(THEMES[1]) },
        { text = THEMES[2].label, callback = setTheme(THEMES[2]) },
        { text = THEMES[3].label, callback = setTheme(THEMES[3]) },
        { text = THEMES[4].label, callback = setTheme(THEMES[4]) },
    }, rowW, L.btn, L.gap, 32)
    local actionRow = K.row({
        { text = "New", callback = function() newPuzzle(); root:refresh(true) end },
        { text = "Clear", callback = function()
            sel = nil
            updateStatus()
            root:refresh()
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, rowW, L.btn, L.gap, 34)

    root = K.root(L, {
        title = "Word Search", status = status, board = gridBoard,
        rows = { listBoard, indent(themeRow), indent(actionRow) }, on_close = on_close,
    })
    local function restore()
        local g = gst and gst:readSetting("game")
        if type(g) ~= "table" or type(g.grid) ~= "table" or type(g.words) ~= "table" or #g.words ~= NWORDS then return false end
        for _, w in ipairs(g.words) do if type(w) ~= "table" or type(w.text) ~= "string" then return false end end
        theme = THEMES[g.theme] or THEMES[1]
        grid, words, foundCells, sel = g.grid, g.words, g.foundCells or {}, nil
        updateStatus()
        markTheme()
        return true
    end
    if not restore() then newPuzzle() end
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app
