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
            background = Blitbuffer.ColorRGB32(221, 227, 245, 0xFF),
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
        background = Blitbuffer.ColorRGB32(16, 48, 128, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== Poems: public-domain poems (poets died before 1930), paged reader =====
local TextBoxWidget = require("ui/widget/textboxwidget")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local W, H = Screen:getWidth(), Screen:getHeight()
local u = W / 1072

local ROWS = 7                       -- list rows per page
local FONTS = { 30, 36, 44, 52, 62 } -- reading sizes (K.fs px), A- / A+ steps through these
local LIST_BTN = math.floor(104 * u)
local MAIN_BTN = math.floor(128 * u)
local HDR = math.floor(110 * u)
local STAT = math.floor(84 * u)
local BTN = math.floor(112 * u)
local SIDE = math.floor(36 * u)
local BW = W - 2 * SIDE
local GAP = math.floor(14 * u)
local HEAD_T, HEAD_A = math.floor(84 * u), math.floor(50 * u)
local FOOT = 2 * BTN + 3 * GAP + math.floor(24 * u)
local BODY_H = H - HEAD_T - HEAD_A - FOOT - GAP - 4  -- reading area height

local function full(r) return HorizontalGroup:new{ HorizontalSpan:new{ width = SIDE }, r } end
local function fullRow(specs, h, px) return full(K.row(specs, BW, h, GAP, px)) end
local function spacer() return VerticalSpan:new{ width = GAP } end

-- measure the height a text block needs at a given reading size
local function measureH(text, w, px)
    local tb = TextBoxWidget:new{ text = text, face = Font:getFace("cfont", K.fs(px)), width = w, alignment = "center" }
    local h = tb:getSize().h
    tb:free()
    return h
end

local function stanzas(text)
    local out = {}
    for s in (text .. "\n\n"):gmatch("(.-)\n\n") do
        if s ~= "" then out[#out + 1] = s end
    end
    return out
end

-- split a poem into pages that each fit the body height (stanza by stanza, lines if needed)
local function paginate(text, w, bh, px)
    local pages, cur = {}, ""
    for _, st in ipairs(stanzas(text)) do
        local cand = (cur == "") and st or (cur .. "\n\n" .. st)
        if measureH(cand, w, px) <= bh then
            cur = cand
        else
            if cur ~= "" then pages[#pages + 1] = cur; cur = "" end
            if measureH(st, w, px) <= bh then
                cur = st
            else
                local acc = ""
                for ln in (st .. "\n"):gmatch("(.-)\n") do
                    local c2 = (acc == "") and ln or (acc .. "\n" .. ln)
                    if acc ~= "" and measureH(c2, w, px) > bh then
                        pages[#pages + 1] = acc; acc = ln
                    else
                        acc = c2
                    end
                end
                cur = acc
            end
        end
    end
    if cur ~= "" then pages[#pages + 1] = cur end
    -- character offset of each page's first line, so a font change keeps the reading place
    local s = 1
    for _, pg in ipairs(pages) do
        local first = pg:match("^[^\n]*")
        local pos = text:find(first, s, true) or s
        pg.start = pos
        s = pos
    end
    return pages
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.poems = function(on_close)
    math.randomseed(os.time())
    local KT = package.loaded["kt_common"]
    local DATA = dofile(plugin_dir .. "/data.lua")
    local st = K.settings("poems")
    local favs = st and st:readSetting("favs") or {}
    if type(favs) ~= "table" then favs = {} end
    local fidx = tonumber(st and st:readSetting("font")) or 3
    if fidx < 1 or fidx > #FONTS then fidx = 3 end
    local function save(k, v)
        if not st then return end
        pcall(function() st:saveSetting(k, v); st:flush() end)
    end
    local function keyOf(i) return DATA[i].author .. "|" .. DATA[i].title end

    -- poets, sorted by name, each with its poem indexes sorted by title
    local POETS, byName = {}, {}
    for i, p in ipairs(DATA) do
        if not byName[p.author] then
            byName[p.author] = { name = p.author, idx = {} }
            POETS[#POETS + 1] = byName[p.author]
        end
        table.insert(byName[p.author].idx, i)
    end
    table.sort(POETS, function(a, b) return a.name < b.name end)
    for _, pt in ipairs(POETS) do
        table.sort(pt.idx, function(a, b) return DATA[a].title < DATA[b].title end)
    end

    local pageCache = {}
    local function getPages(i, f)
        local ck = i .. "|" .. f
        if not pageCache[ck] then
            local ok, pages = pcall(paginate, DATA[i].text, BW - 40, BODY_H, FONTS[f])
            pageCache[ck] = ok and pages or { { text = DATA[i].text, start = 1 } }
        end
        return pageCache[ck]
    end

    local nav = { cur = nil }
    local show, quit, mainMenu, poets, reader

    function show(root)
        if nav.cur then UIManager:close(nav.cur) end
        nav.cur = root
        UIManager:show(root)
        UIManager:setDirty(root, "full")
    end
    function quit()
        if nav.cur then UIManager:close(nav.cur); nav.cur = nil end
        if on_close then on_close() end
    end

    -- full-screen root; back() runs on the Back key, swipe(dir) on swipes
    local function screen(children, back, swipe)
        local vg = VerticalGroup:new{ align = "center" }
        for _, c in ipairs(children) do vg[#vg + 1] = c end
        local root = InputContainer:new{
            name = "kt_poems", covers_fullscreen = true,
            dimen = Geom:new{ x = 0, y = 0, w = W, h = H },
            FrameContainer:new{ background = WHITE, bordersize = 0, padding = 0, margin = 0,
                width = W, height = H, vg },
        }
        root.key_events = { KTBack = { { "Back" } } }
        function root:onKTBack() back() return true end
        if swipe then
            root.ges_events = { KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } } }
            function root:onKTSwipe(_, ges) swipe(ges.direction) return true end
        end
        local count = 0
        function root:refresh(force_full)
            count = count + 1
            UIManager:setDirty(self, (force_full or count % 12 == 0) and "full" or "ui")
        end
        return root
    end

    -- title band: the kit's (category colour, ✕ = back) when it is loaded, else a plain title line
    local function band(title, back)
        local KK = package.loaded["ktkit"]
        if KK and KK.header then
            return KK.header({ W = W, header = HDR, u = W / 1072 }, title, KK.theme and KK.theme.accent or KK.C.orange, back)
        end
        local ttl = K.status(W, HDR, 56)
        ttl.set(title)
        return ttl.widget
    end

    -- title + one-line status + paged list of { text, cb } rows + Back
    local function pagedList(o, page)
        local n = #o.items
        local pages = math.max(1, math.ceil(n / ROWS))
        page = math.min(math.max(page or 1, 1), pages)
        local sub = K.status(W, STAT, 30)
        sub.set(n == 0 and o.empty or string.format("%s  -  page %d of %d", o.sub, page, pages))
        local ch = { band(o.title, o.back), sub.widget, spacer() }
        for i = (page - 1) * ROWS + 1, math.min(n, page * ROWS) do
            ch[#ch + 1] = fullRow({ { text = o.items[i].text, callback = o.items[i].cb } }, LIST_BTN, 32)
            ch[#ch + 1] = spacer()
        end
        if pages > 1 then
            ch[#ch + 1] = fullRow({
                { text = "< Prev", callback = function() show(pagedList(o, page - 1)) end },
                { text = "Next >", callback = function() show(pagedList(o, page + 1)) end },
            }, BTN, 34)
            ch[#ch + 1] = spacer()
        end
        ch[#ch + 1] = fullRow({ { text = "Back", callback = o.back } }, BTN, 34)
        return screen(ch, o.back)
    end

    function mainMenu()
        local nFav = 0
        for i in ipairs(DATA) do if favs[keyOf(i)] then nFav = nFav + 1 end end
        local today = math.floor(os.time() / 86400) % #DATA + 1
        local sub = K.status(W, STAT, 30)
        sub.set("Today: " .. DATA[today].title)
        local ch = { band("Poems", quit), sub.widget, spacer() }
        local specs = {
            { "Browse by poet", function() poets(1) end },
            { "Poem of the day", function() reader(today, mainMenu) end },
            { "Random poem", function() reader(math.random(#DATA), mainMenu) end },
            { "Favourites (" .. nFav .. ")", function()
                local items = {}
                for i, p in ipairs(DATA) do
                    if favs[keyOf(i)] then items[#items + 1] = { text = p.title, cb = function() reader(i, mainMenu) end } end
                end
                show(pagedList({ title = "Favourites", sub = nFav .. " saved", empty = "No favourites yet. Tap Favourite while reading.",
                    items = items, back = mainMenu }, 1))
            end },
            { "Exit", quit },
        }
        for k, s in ipairs(specs) do
            ch[#ch + 1] = fullRow({ { text = s[1], callback = s[2] } }, MAIN_BTN, 36)
            if k < #specs then ch[#ch + 1] = spacer() end
        end
        show(screen(ch, quit))
    end

    function poets(page)
        local items = {}
        for k, pt in ipairs(POETS) do
            items[k] = { text = string.format("%s  (%d)", pt.name, #pt.idx), cb = function()
                local poems = {}
                for _, i in ipairs(pt.idx) do
                    poems[#poems + 1] = { text = DATA[i].title, cb = function() reader(i, function() poets(1) end) end }
                end
                show(pagedList({ title = pt.name, sub = #pt.idx .. " poems", items = poems, back = function() poets(1) end }, 1))
            end }
        end
        show(pagedList({ title = "Poets", sub = #POETS .. " poets", items = items, back = mainMenu }, page))
    end

    function reader(i, back)
        local p = DATA[i]
        local key = keyOf(i)
        local root, pages, pageIdx
        local midBtn, favBtn
        local function refresh()
            K.setBtn(midBtn, pageIdx .. " / " .. #pages)
            K.setBtn(favBtn, favs[key] and "Unfavourite" or "Favourite", favs[key])
            root:refresh()
        end
        local function turn(d)
            local n = math.max(1, math.min(#pages, pageIdx + d))
            if n ~= pageIdx then pageIdx = n; refresh() end
        end
        local function fontStep(d)
            local old = pages[pageIdx].start
            fidx = math.max(1, math.min(#FONTS, fidx + d))
            save("font", fidx)
            pages = getPages(i, fidx)
            pageIdx = 1
            for k, pg in ipairs(pages) do if pg.start <= old then pageIdx = k else break end end
            refresh()
        end
        local function toggleFav()
            favs[key] = (not favs[key]) and true or nil
            save("favs", favs)
            refresh()
        end

        pages = getPages(i, fidx)
        pageIdx = 1
        local tTitle = K.status(W, HEAD_T, 40)
        tTitle.set(p.title)
        local tAuth = K.status(W, HEAD_A, 28)
        tAuth.set(p.author)
        local board = K.board(BW, BODY_H, function(_, bb, x, y)
            local tb = TextBoxWidget:new{ text = pages[pageIdx].text, face = Font:getFace("cfont", K.fs(FONTS[fidx])),
                width = BW - 40, alignment = "center" }
            local s = tb:getSize()
            tb:paintTo(bb, x + 20, y + math.floor((BODY_H - s.h) / 2))
            tb:free()
        end, function(_, px) turn(px < BW / 2 and -1 or 1) end)

        local row1 = K.row({
            { text = "< Prev", callback = function() turn(-1) end },
            { text = "1 / 1" },
            { text = "Next >", callback = function() turn(1) end },
        }, BW, BTN, GAP, 34)
        midBtn = row1.buttons[2]
        local row2 = K.row({
            { text = "A-", callback = function() fontStep(-1) end },
            { text = "A+", callback = function() fontStep(1) end },
            { text = "Favourite", callback = toggleFav },
            { text = "Back", callback = back },
        }, BW, BTN, GAP, 34)
        favBtn = row2.buttons[3]

        root = screen({
            tTitle.widget, tAuth.widget,
            full(board), spacer(),
            full(row1), spacer(),
            full(row2),
        }, back, function(dir)
            if dir == "west" then turn(1) elseif dir == "east" then turn(-1) end
        end)
        show(root)
        refresh()
    end

    mainMenu()
    return nil
end

return WidgetContainer:extend{ name = "kt_poems", is_doc_only = false }
