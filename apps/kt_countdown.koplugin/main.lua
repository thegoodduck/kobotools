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
            background = Blitbuffer.ColorRGB32(221, 230, 255, 0xFF),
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
        background = Blitbuffer.ColorRGB32(32, 80, 208, 0xFF), bordersize = 0, padding = 0, margin = 0,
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
-- ===== Countdown: named dates, days to go / days ago, saved with LuaSettings =====
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")

local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local PER = 7 -- rows per page

-- Days since 1970-01-01 for a proleptic Gregorian date (Howard Hinnant's algorithm).
local function daysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

-- "YYYY-MM-DD" -> day number, or nil if it is not a real calendar date
local function parseDate(s)
    if type(s) ~= "string" then return nil end
    local y, m, d = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if m < 1 or m > 12 or d < 1 then return nil end
    local ny, nm = y, m + 1
    if nm > 12 then ny, nm = y + 1, 1 end
    if d > daysFromCivil(ny, nm, 1) - daysFromCivil(y, m, 1) then return nil end
    return daysFromCivil(y, m, d)
end

local function todayZ()
    local t = os.date("*t") -- local calendar date
    return daysFromCivil(t.year, t.month, t.day)
end

-- draw one line of text; align "left" | "right" | "center" inside the box (x, y, w, h)
local function put(bb, text, px, bold, x, y, w, h, align, maxw, gray)
    local tw = TextWidget:new{
        text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold, max_width = maxw,
        fgcolor = gray and Blitbuffer.COLOR_GRAY_7 or BLACK,
    }
    local s = tw:getSize()
    local dx = 0
    if align == "right" then dx = w - s.w elseif align == "center" then dx = math.floor((w - s.w) / 2) end
    tw:paintTo(bb, x + dx, y + math.floor((h - s.h) / 2))
    tw:free()
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.countdown = function(on_close)
    local settings = K.settings("countdown")
    local items = settings and settings:readSetting("items") or {}
    if type(items) ~= "table" then items = {} end
    local page = 1

    local function save()
        if not settings then return end
        pcall(function()
            settings:saveSetting("items", items)
            settings:flush()
        end)
    end

    local function sortItems()
        table.sort(items, function(a, b)
            return (parseDate(a.date) or 0) < (parseDate(b.date) or 0)
        end)
    end

    local function pages()
        return math.max(1, math.ceil(#items / PER))
    end

    local L = K.layout(1)
    local BW = L.W - 2 * L.side
    -- full-height list: K.layout caps the board at the screen width, so compute it here
    local BH = L.H - L.header - L.status - L.gap - (L.btn + L.gap) - L.bottom
    local ROWH = math.floor(BH / PER)
    local root
    local status = K.status(L.W, L.status, 34)

    local function setStatus()
        local n = #items
        status.set(string.format("%d countdown%s  -  page %d of %d  -  tap a row to delete",
            n, n == 1 and "" or "s", page, pages()))
    end

    local function refresh()
        setStatus()
        root:refresh()
    end

    local function paint(_, bb, x, y)
        local tz = todayZ()
        local first = (page - 1) * PER
        if #items == 0 then
            put(bb, "No countdowns yet. Tap ADD.", 40, false, x, y, BW, BH, "center")
            return
        end
        for k = 1, PER do
            local it = items[first + k]
            if not it then break end
            local z = parseDate(it.date) or tz
            local diff = z - tz
            local ry = y + (k - 1) * ROWH
            put(bb, it.name, 48, true, x + 36, ry + 22, BW - 330, 60, "left", BW - 330)
            put(bb, it.date .. "   " .. DAYS[(z + 4) % 7 + 1], 28, false, x + 36, ry + 86, BW - 330, 40,
                "left", BW - 330, true)
            local num, label
            if diff > 0 then
                num, label = tostring(diff), "days to go"
            elseif diff == 0 then
                num, label = "0", "TODAY"
            else
                num, label = tostring(-diff), "days ago"
            end
            put(bb, num, 72, true, x + BW - 300, ry + 20, 200, 84, "right")
            put(bb, label, 28, false, x + BW - 300, ry + 104, 200, 36, "right", nil, true)
            bb:paintRect(x + 36, ry + ROWH - 2, BW - 72, 2, Blitbuffer.COLOR_GRAY_5)
        end
    end

    local function deleteItem(it)
        for i, v in ipairs(items) do
            if v == it then
                table.remove(items, i)
                break
            end
        end
        save()
        if page > pages() then page = pages() end
        refresh()
    end

    local function onTap(_, _, by)
        local it = items[(page - 1) * PER + math.floor(by / ROWH) + 1]
        if not it then return end
        UIManager:show(ConfirmBox:new{
            text = "Delete countdown \"" .. it.name .. "\"?", ok_text = "Delete",
            ok_callback = function() deleteItem(it) end,
        })
    end

    local function addDialog()
        local d
        d = InputDialog:new{
            title = "New countdown", input = "", input_hint = "YYYY-MM-DD name",
            buttons = { {
                { text = "Cancel", id = "close", callback = function() UIManager:close(d) end },
                { text = "Add", is_enter_default = true, callback = function()
                    local raw = d:getInputText() or ""
                    local ds, name = raw:match("^%s*(%d%d%d%d%-%d%d%-%d%d)%s+(.-)%s*$")
                    if not ds or name == "" or not parseDate(ds) then
                        UIManager:show(InfoMessage:new{
                            text = "Use: YYYY-MM-DD name\nExample: 2027-12-25 Christmas",
                        })
                        return
                    end
                    UIManager:close(d)
                    items[#items + 1] = { name = name, date = ds }
                    sortItems()
                    save()
                    page = 1
                    for i, v in ipairs(items) do
                        if v.name == name and v.date == ds then page = math.ceil(i / PER) break end
                    end
                    refresh()
                end },
            } },
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local row = K.row({
        { text = "Add", callback = addDialog },
        { text = "< Prev", callback = function()
            if page > 1 then page = page - 1; refresh() end
        end },
        { text = "Next >", callback = function()
            if page < pages() then page = page + 1; refresh() end
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 30)

    sortItems()
    setStatus()
    root = K.root(L, {
        title = "Countdown", status = status,
        board = K.board(BW, BH, paint, onTap),
        rows = { indent(row) }, on_close = on_close,
    })
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_countdown", is_doc_only = false }
