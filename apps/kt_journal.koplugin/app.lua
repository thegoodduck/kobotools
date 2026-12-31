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
            background = Blitbuffer.ColorRGB32(213, 243, 243, 0xFF),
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
        background = Blitbuffer.ColorRGB32(0, 136, 136, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== Journal: one .txt file per day, rotating writing prompt =====
local InputDialog = require("ui/widget/inputdialog")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local TextViewer = require("ui/widget/textviewer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local lfs = require("libs/libkoreader-lfs")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
-- first n bytes of s, never ending inside a UTF-8 character
local function ucut(s, n)
    if #s <= n then return s end
    while n > 0 and (s:byte(n + 1) or 0) >= 0x80 and (s:byte(n + 1) or 0) < 0xC0 do n = n - 1 end
    return s:sub(1, n)
end

local ROWS = 7
local LIST_BTN = 104

local function journalDir()
    local KT = package.loaded["kt_common"]
    if lfs.attributes("/mnt/onboard", "mode") == "directory" then
        local d = "/mnt/onboard/Journal"
        if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
        return d
    end
    return KT.dataDir("journal") -- desktop test copy
end

local function epochDay(date)
    local y, m, d = date:match("^(%d+)-(%d+)-(%d+)$")
    return math.floor(os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }) / 86400)
end

local function dateLabel(date)
    local y, m, d = date:match("^(%d+)-(%d+)-(%d+)$")
    return os.date("%A %d %B %Y", os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }))
end

local function readFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    local PROMPTS = dofile(plugin_dir .. "/data.lua")
    local KT = package.loaded["kt_common"]
    local st = K.settings("journal")
    local shift = tonumber(st and st:readSetting("shift")) or 0
    local dir = journalDir()
    local function pathFor(date) return dir .. "/" .. date .. ".txt" end
    local function promptFor(date)
        return PROMPTS[(epochDay(date) + shift) % #PROMPTS + 1]
    end
    local today = os.date("%Y-%m-%d")

    local function entries()
        local list = {}
        for f in lfs.dir(dir) do
            if f:match("^%d%d%d%d%-%d%d%-%d%d%.txt$") then
                list[#list + 1] = f:sub(1, 10)
            end
        end
        table.sort(list, function(a, b) return a > b end)
        return list
    end

    local nav = { cur = nil }
    local show, home, pastList, entryScreen, editor

    local function show_(root)
        if nav.cur then UIManager:close(nav.cur) end
        nav.cur = root
        UIManager:show(root)
        UIManager:setDirty(root, "full")
    end
    show = show_
    local function quit()
        if nav.cur then UIManager:close(nav.cur); nav.cur = nil end
        if on_close then on_close() end
    end

    local function firstLine(text, n)
        local line = text:match("[^\n]+") or ""
        line = line:gsub("^%s+", "")
        if #line > n then line = ucut(line, n) .. "..." end
        return line
    end

    local function saveEntry(date, text)
        local path = pathFor(date)
        if text:match("^%s*$") then
            if lfs.attributes(path, "mode") then os.remove(path) end
            return true
        end
        local f, err = io.open(path, "wb")
        if not f then
            UIManager:show(InfoMessage:new{ text = "Could not save: " .. tostring(err) })
            return false
        end
        f:write(text)
        f:close()
        return true
    end

    -- full-screen writing box; onDone runs after Save & close or Cancel
    function editor(date, prompt, onDone)
        local orig = readFile(pathFor(date)) or ""
        local d
        d = InputDialog:new{
            title = dateLabel(date),
            description = prompt,
            input = orig,
            input_hint = "Write freely. Nothing leaves this device.",
            input_face = Font:getFace("cfont", 26),
            fullscreen = true,
            condensed = true,
            allow_newline = true,
            cursor_at_end = true,
            add_nav_bar = true,
            scroll_by_pan = true,
            keyboard_visible = orig == "",
            buttons = {{
                { text = "Cancel", id = "close", callback = function()
                    if d:getInputText() ~= orig then
                        UIManager:show(ConfirmBox:new{ text = "Discard changes?", ok_text = "Discard",
                            ok_callback = function() UIManager:close(d); onDone() end })
                    else
                        UIManager:close(d); onDone()
                    end
                end },
                { text = "Save", callback = function()
                    local text = d:getInputText()
                    if saveEntry(date, text) then
                        orig = text
                        UIManager:show(InfoMessage:new{ text = "Saved", timeout = 1 })
                    end
                end },
                { text = "Save & close", callback = function()
                    local text = d:getInputText()
                    if saveEntry(date, text) then
                        UIManager:close(d); onDone()
                    end
                end },
            }},
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    local function full(r) return HorizontalGroup:new{ HorizontalSpan:new{ width = 36 }, r } end
    local function fullRow(specs, h, px)
        local L = K.layout(1)
        return full(K.row(specs, L.W - 72, h, 14, px))
    end

    function home()
        local L = K.layout(3)
        local BW = L.W - 2 * L.side
        local BOARD_H = L.H - L.header - L.status - L.gap - 3 * (L.btn + L.gap)
        local status = K.status(L.W, L.status, 30)
        local hasToday = lfs.attributes(pathFor(today), "mode") ~= nil
        status.set(dateLabel(today) .. (hasToday and "   -   written" or "   -   not written yet"))
        local board = K.board(BW, BOARD_H, function(_, bb, x, y)
            local text = readFile(pathFor(today))
            local parts = {
                { text = "Today's prompt", px = 28, bold = true },
                { text = promptFor(today), px = 46, gap = 12 },
                { text = (text and text:match("%S")) and ucut(text, 220) or "Nothing written yet.", px = 30, gap = 50 },
            }
            local boxes, sum = {}, 0
            for i, pt in ipairs(parts) do
                local tb = TextBoxWidget:new{ text = pt.text, face = Font:getFace("cfont", K.fs(pt.px)),
                    bold = pt.bold, width = BW - 60, alignment = "center" }
                local gap = i > 1 and pt.gap or 0
                boxes[i] = { tb = tb, gap = gap, sz = tb:getSize() }
                sum = sum + gap + boxes[i].sz.h
            end
            local cy = y + math.floor((BOARD_H - sum) / 2)
            for _, b in ipairs(boxes) do
                cy = cy + b.gap
                b.tb:paintTo(bb, x + 30, cy)
                cy = cy + b.sz.h
                b.tb:free()
            end
        end)
        local row1 = K.row({ { text = hasToday and "Edit today's entry" or "Write today's entry",
            callback = function() editor(today, promptFor(today), function() show(home()) end) end } },
            BW, L.btn, L.gap, 34)
        local row2 = K.row({
            { text = "Past entries", callback = function() show(pastList(1)) end },
            { text = "Another prompt", callback = function()
                shift = shift + 1 + math.random(#PROMPTS - 1)
                if st then pcall(function() st:saveSetting("shift", shift); st:flush() end) end
                show(home())
            end },
        }, BW, L.btn, L.gap, 34)
        local row3 = K.row({ { text = "Exit", callback = function() nav.cur:exit() end } }, BW, L.btn, L.gap, 34)
        local root = K.root(L, {
            title = "Journal", status = status, board = board,
            rows = { full(row1), full(row2), full(row3) }, on_close = quit,
        })
        root.exit = function(self) UIManager:close(self); quit() end
        return root
    end

    -- paged list of past entries
    function pastList(page)
        local list = entries()
        local n = #list
        local pages = math.max(1, math.ceil(n / ROWS))
        page = math.min(math.max(page or 1, 1), pages)
        local L = K.layout(1)
        local status = K.status(L.W, L.status, 30)
        status.set(n == 0 and "No entries yet" or string.format("%d entries  -  page %d of %d", n, page, pages))
        local rows = {}
        for i = (page - 1) * ROWS + 1, math.min(n, page * ROWS) do
            local date = list[i]
            local text = readFile(pathFor(date)) or ""
            rows[#rows + 1] = fullRow({ { text = date .. "   " .. firstLine(text, 26),
                callback = function() show(entryScreen(date)) end } }, LIST_BTN, 30)
            rows[#rows + 1] = VerticalSpan:new{ width = 14 }
        end
        if pages > 1 then
            rows[#rows + 1] = fullRow({
                { text = "< Prev", callback = function() show(pastList(page - 1)) end },
                { text = "Next >", callback = function() show(pastList(page + 1)) end },
            }, 112, 34)
            rows[#rows + 1] = VerticalSpan:new{ width = 14 }
        end
        rows[#rows + 1] = fullRow({ { text = "Back", callback = function() show(home()) end } }, 112, 34)
        local root = K.root(L, { title = "Past entries", status = status,
            board = VerticalSpan:new{ width = 0 }, rows = rows, on_close = quit })
        root.exit = function(self) UIManager:close(self); show(home()) end
        return root
    end

    -- one entry: summary, Read (scrollable), Edit, Delete, Back
    function entryScreen(date)
        local text = readFile(pathFor(date)) or ""
        local words = select(2, text:gsub("%S+", ""))
        local L = K.layout(4)
        local BW = L.W - 2 * L.side
        local BOARD_H = L.H - L.header - L.status - L.gap - 4 * (L.btn + L.gap)
        local status = K.status(L.W, L.status, 30)
        status.set(string.format("%d words", words))
        local board = K.board(BW, BOARD_H, function(_, bb, x, y)
            local tb = TextBoxWidget:new{ text = dateLabel(date), face = Font:getFace("cfont", K.fs(44)),
                bold = true, width = BW - 60, alignment = "center" }
            local tp = TextBoxWidget:new{ text = ucut(text, 260) .. (#text > 260 and " ..." or ""),
                face = Font:getFace("cfont", K.fs(30)), width = BW - 60, alignment = "left" }
            local h1, h2 = tb:getSize().h, tp:getSize().h
            local top = y + math.floor((BOARD_H - h1 - h2 - 40) / 2)
            tb:paintTo(bb, x + 30, top)
            tp:paintTo(bb, x + 30, top + h1 + 40)
            tb:free(); tp:free()
        end)
        local rows = {
            full(K.row({ { text = "Read", callback = function()
                UIManager:show(TextViewer:new{ title = dateLabel(date), text = text ~= "" and text or "(empty)" })
            end } }, BW, L.btn, L.gap, 34)),
            full(K.row({ { text = "Edit", callback = function()
                editor(date, nil, function() show(entryScreen(date)) end)
            end } }, BW, L.btn, L.gap, 34)),
            full(K.row({ { text = "Delete", callback = function()
                UIManager:show(ConfirmBox:new{ text = "Delete the entry for " .. date .. "?", ok_text = "Delete",
                    ok_callback = function()
                        os.remove(pathFor(date))
                        show(pastList(1))
                    end })
            end } }, BW, L.btn, L.gap, 34)),
            full(K.row({ { text = "Back", callback = function() show(pastList(1)) end } }, BW, L.btn, L.gap, 34)),
        }
        local root = K.root(L, { title = "Entry", status = status, board = board, rows = rows, on_close = quit })
        root.exit = function(self) UIManager:close(self); show(pastList(1)) end
        return root
    end

    show(home())
end

return __kt_app
