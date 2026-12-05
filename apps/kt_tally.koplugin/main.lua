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

-- ===== Tally =====
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Menu = require("ui/widget/menu")

-- centred text, freed after painting
local function ctext(bb, s, px, x, y, w, h, white, bold)
    local tw = TextWidget:new{ text = s, face = Font:getFace("cfont", K.fs(px)), bold = bold,
        fgcolor = white and WHITE or BLACK }
    local sz = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - sz.w) / 2), y + math.floor((h - sz.h) / 2))
    tw:free()
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tally = function(on_close)
    local st = K.settings("tally")
    local counters, cur = {}, 1
    do
        local cs = st and st:readSetting("counters")
        if type(cs) == "table" and #cs >= 1 then
            for i, c in ipairs(cs) do
                if type(c) ~= "table" then c = {} end
                counters[i] = { name = tostring(c.name or ("Counter " .. i)), count = tonumber(c.count) or 0 }
            end
        else
            counters = { { name = "Counter 1", count = 0 } }
        end
        local c = st and st:readSetting("cur")
        cur = tonumber(c) or 1
        if cur < 1 or cur > #counters then cur = 1 end
    end

    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("counters", counters)
            st:saveSetting("cur", cur)
            st:flush()
        end)
    end

    local L = K.layout(3)
    local BW = L.W - 2 * L.side
    local PLUS = math.floor(340 * L.u)
    local BHC = L.H - L.header - L.status - L.gap - (PLUS + L.gap) - 2 * (L.btn + L.gap) - L.bottom
    local status = K.status(L.W, L.status, 34)
    local root, menu

    local function indent(w)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, w }
    end

    local function statusText()
        return counters[cur].name .. "   (" .. cur .. " of " .. #counters .. ")"
    end

    local function updateView()
        status.set(statusText())
        root:refresh(false)
    end

    local function bump(d)
        counters[cur].count = counters[cur].count + d
        save()
        updateView()
    end

    local function go(d)
        if #counters < 2 then return end
        cur = ((cur - 1 + d) % #counters) + 1
        save()
        updateView()
    end

    local function resetCurrent()
        UIManager:show(ConfirmBox:new{
            text = "Reset '" .. counters[cur].name .. "' to 0?",
            ok_text = "Reset",
            ok_callback = function()
                counters[cur].count = 0
                save()
                updateView()
            end,
        })
    end

    -- single-line text prompt; onSave receives the trimmed text (never empty)
    local function askName(title, initial, onSave)
        local dlg
        dlg = InputDialog:new{
            title = title,
            input = initial,
            buttons = {{
                { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                { text = "Save", is_enter_default = true, callback = function()
                    local v = dlg:getInputText() or ""
                    v = v:gsub("^%s+", ""):gsub("%s+$", "")
                    UIManager:close(dlg)
                    if v ~= "" then onSave(v:sub(1, 24)) end
                end },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    local function deleteCurrent()
        if #counters <= 1 then
            UIManager:show(InfoMessage:new{ text = "Keep at least one counter." })
            return
        end
        UIManager:show(ConfirmBox:new{
            text = "Delete '" .. counters[cur].name .. "' and its count?",
            ok_text = "Delete",
            ok_callback = function()
                table.remove(counters, cur)
                if cur > #counters then cur = #counters end
                save()
                updateView()
            end,
        })
    end

    local function openMenu()
        local items = {}
        for i, c in ipairs(counters) do
            local idx = i
            items[#items + 1] = {
                text = c.name .. ":  " .. c.count .. (idx == cur and "   (current)" or ""),
                callback = function() cur = idx; save(); updateView() end,
            }
        end
        items[#items + 1] = { text = "+ New counter", callback = function()
            askName("New counter name", "Counter " .. (#counters + 1), function(v)
                counters[#counters + 1] = { name = v, count = 0 }
                cur = #counters
                save()
                updateView()
            end)
        end }
        items[#items + 1] = { text = "Rename current counter", callback = function()
            askName("Rename counter", counters[cur].name, function(v)
                counters[cur].name = v
                save()
                updateView()
            end)
        end }
        items[#items + 1] = { text = "Delete current counter", callback = deleteCurrent }
        menu = Menu:new{
            title = "Counters",
            item_table = items,
            width = L.W, height = L.H,
            items_per_page = 8,
            close_callback = function() UIManager:close(menu) end,
        }
        UIManager:show(menu)
    end

    local function paintCount(self, bb, x, y)
        local s = tostring(counters[cur].count)
        local px = (#s <= 4) and 300 or math.max(120, 300 - (#s - 4) * 45)
        ctext(bb, s, px, x, y, BW, BHC, false, true)
    end

    local plusRow = K.row({
        { text = "+1", callback = function() bump(1) end },
    }, BW, PLUS, L.gap, 170)
    local row2 = K.row({
        { text = "-1", callback = function() bump(-1) end },
        { text = "Reset", callback = resetCurrent },
        { text = "Exit", callback = function() root:exit() end },
    }, BW, L.btn, L.gap, 36)
    local row3 = K.row({
        { text = "< Prev", callback = function() go(-1) end },
        { text = "Next >", callback = function() go(1) end },
        { text = "Counters", callback = openMenu },
    }, BW, L.btn, L.gap, 36)

    status.set(statusText())
    root = K.root(L, {
        title = "Tally",
        status = status,
        board = indent(K.board(BW, BHC, paintCount)),
        rows = { indent(plusRow), indent(row2), indent(row3) },
        on_close = on_close,
    })
    UIManager:show(root)
    root:refresh(true)
end

return WidgetContainer:extend{ name = "kt_tally", is_doc_only = false }
