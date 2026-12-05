-- Small shared UI toolkit for kobotools productivity apps (e-ink friendly, big touch targets).
-- Each app plugin carries an identical copy and loads it with dofile (see main.lua).
local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TopContainer = require("ui/widget/container/topcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")

local Screen = Device.screen
local UI = {}

UI.sw = Screen:getWidth()
UI.sh = Screen:getHeight()
UI.margin = 24
UI.title_h = 110
UI.BLACK, UI.WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
-- colour theme from kt_kit (set when running as a Claude App); nil on plain KOReader
UI.th = package.loaded["ktkit"] and package.loaded["ktkit"].theme
UI.GRAY, UI.LGRAY = Blitbuffer.COLOR_GRAY_9, Blitbuffer.COLOR_GRAY_E

function UI.face(size) return Font:getFace("cfont", size) end

function UI.text(str, size, o)
    o = o or {}
    return TextWidget:new{
        text = str, face = UI.face(size or 24), bold = o.bold,
        max_width = o.max_width, fgcolor = o.fg or UI.BLACK, padding = o.padding or 0,
    }
end

function UI.para(str, size, width, o)
    o = o or {}
    return TextBoxWidget:new{
        text = str, face = UI.face(size or 24), width = width, bold = o.bold,
        alignment = o.align or "left", fgcolor = o.fg or UI.BLACK,
        height = o.height, height_overflow_show_ellipsis = o.height and true or nil,
    }
end

-- Fixed-size box with content aligned top-left.
function UI.fixed(widget, w, h)
    return TopContainer:new{ dimen = Geom:new{ w = w, h = h }, widget }
end

function UI.vspace(h) return VerticalSpan:new{ width = h } end
function UI.hspace(w) return HorizontalSpan:new{ width = w } end
function UI.hline(w, color)
    return LineWidget:new{ dimen = Geom:new{ w = w, h = 2 }, background = color or UI.GRAY }
end

-- Horizontal row of widgets separated by gap.
function UI.hrow(widgets, gap)
    local g = HorizontalGroup:new{ align = "center" }
    for i, w in ipairs(widgets) do
        if i > 1 and gap and gap > 0 then table.insert(g, UI.hspace(gap)) end
        table.insert(g, w)
    end
    return g
end

function UI.vcol(widgets, gap, align)
    local g = VerticalGroup:new{ align = align or "left" }
    for i, w in ipairs(widgets) do
        if i > 1 and gap and gap > 0 then table.insert(g, UI.vspace(gap)) end
        table.insert(g, w)
    end
    return g
end

-- Tappable box. o: text,w,h,size,cb,hold,bold,dark,bg,border,enabled,radius,align,widget
local Btn = InputContainer:extend{}
function Btn:init()
    local o = self.o
    local fg = UI.BLACK
    if o.dark then fg = UI.WHITE end
    if o.enabled == false then fg = Blitbuffer.COLOR_GRAY_9 end
    local inner
    if o.widget then
        inner = o.widget
    else
        inner = TextWidget:new{
            text = o.text, face = UI.face(o.size or 28), bold = o.bold ~= false,
            fgcolor = fg, max_width = o.w - 2 * (o.border or 3) - 8, padding = 0,
        }
    end
    local bs = o.border or 3
    local content
    if o.align == "left" then
        content = LeftContainer:new{ dimen = Geom:new{ w = o.w - 2 * bs - 24, h = o.h - 2 * bs }, inner }
    else
        content = CenterContainer:new{ dimen = Geom:new{ w = o.w - 2 * bs, h = o.h - 2 * bs }, inner }
    end
    self.frame = FrameContainer:new{
        bordersize = bs, margin = 0, padding = 0,
        padding_left = o.align == "left" and 24 or 0,
        radius = o.radius or 10,
        color = (o.dark and UI.th) and UI.th.accent or (o.dark and UI.BLACK or (o.enabled == false and UI.GRAY or UI.BLACK)),
        background = o.dark and (UI.th and UI.th.accent or UI.BLACK) or o.bg or ((UI.th and o.border ~= 0) and UI.th.tint or UI.WHITE),
        content,
    }
    self[1] = self.frame
    self.dimen = self.frame:getSize()
    if o.enabled ~= false then
        self.ges_events = {
            TapBtn = { GestureRange:new{ ges = "tap", range = self.dimen } },
            HoldBtn = { GestureRange:new{ ges = "hold", range = self.dimen } },
        }
    end
end
function Btn:onTapBtn()
    if self.o.cb then self.o.cb() end
    return true
end
function Btn:onHoldBtn()
    if self.o.hold then self.o.hold() return true end
end
function UI.btn(o) return Btn:new{ o = o } end

-- Tappable area with arbitrary content (e.g. a list row).
function UI.tappable(widget, w, h, cb, hold)
    return UI.btn{ widget = widget, w = w, h = h, cb = cb, hold = hold, border = 0, radius = 0, align = "left" }
end

--[[ Full-screen app shell.
 UI.app{ title=, on_exit=fn, build=function(app, bw, bh) return widget end,
         on_swipe=function(dir) end, title_extra = widget(optional, shown left of Exit) }
 app:rebuild(region)  -- rebuild whole tree; region (Geom) limits the refresh, nil = whole screen
 app:setTitle(str)
 app:exit()
]]
local App = InputContainer:extend{ covers_fullscreen = true }
function App:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = UI.sw, h = UI.sh }
    self.ges_events = {
        SwipeApp = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self:_compose()
end
function App:_compose()
    local sw, sh = UI.sw, UI.sh
    if self.immersive then -- chrome hidden: build() gets the whole screen
        self[1] = FrameContainer:new{
            bordersize = 0, margin = 0, padding = 0, background = UI.WHITE,
            width = sw, height = sh,
            self.build(self, sw, sh),
        }
        return
    end
    local bh = sh - UI.title_h - 2
    local body = self.build(self, sw, bh)
    local K = UI.th and package.loaded["ktkit"]
    local header, title
    if K and K.header then
        -- the kit's title band (as in every other Claude App): category colour, centred title, ✕ tile
        header = K.header({ W = sw, header = UI.title_h, u = sw / 1072 }, self.title or "", UI.th.accent, function() self:exit() end)
    else
    title = UI.text(self.title or "", 40, { bold = true, max_width = sw - 300 })
    header = HorizontalGroup:new{
        align = "center",
        UI.hspace(UI.margin),
        LeftContainer:new{ dimen = Geom:new{ w = sw - 2 * UI.margin - 190, h = UI.title_h }, title },
        UI.btn{ text = "Exit", w = 170, h = 84, size = 30, bg = UI.WHITE, cb = function() self:exit() end },
        UI.hspace(UI.margin),
    }
    if UI.th then
        title.fgcolor = UI.WHITE
        header = FrameContainer:new{ bordersize = 0, margin = 0, padding = 0, background = UI.th.accent, width = sw, height = UI.title_h, header }
    end
    end
    self[1] = FrameContainer:new{
        bordersize = 0, margin = 0, padding = 0, background = UI.WHITE,
        width = sw, height = sh,
        VerticalGroup:new{
            align = "left",
            header,
            K and K.header and UI.vspace(2) or UI.hline(sw, UI.BLACK),
            body,
        },
    }
end
function App:rebuild(region)
    self:_compose()
    UIManager:setDirty(self, function() return "ui", region or self.dimen end)
end
function App:fullRefresh()
    self:_compose()
    UIManager:setDirty(self, "full")
end
function App:setTitle(t) self.title = t end
function App:onSwipeApp(arg, ges)
    if self.on_swipe then
        self.on_swipe(ges.direction)
        return true
    end
end
function App:exit()
    if self.before_exit then pcall(self.before_exit) end
    UIManager:close(self)
    if self.on_exit then self.on_exit() end
end
function App:onCloseWidget()
    if self.on_close_widget then pcall(self.on_close_widget) end
end
function UI.app(o)
    local a = App:new(o)
    UIManager:show(a)
    return a
end

-- Text input dialog. cb(text) is only called on Save.
function UI.input(o)
    local d
    d = InputDialog:new{
        title = o.title, input = o.text or "", input_hint = o.hint,
        input_type = o.number and "number" or nil,
        allow_newline = o.multiline,
        buttons = {{
            { text = "Cancel", id = "close", callback = function() UIManager:close(d) end },
            { text = o.ok or "Save", is_enter_default = true, callback = function()
                local t = d:getInputText()
                UIManager:close(d)
                if o.cb then o.cb(t) end
            end },
        }},
    }
    UIManager:show(d)
    d:onShowKeyboard()
    return d
end

function UI.confirm(text, ok_text, cb)
    UIManager:show(ConfirmBox:new{ text = text, ok_text = ok_text or "OK", ok_callback = cb })
end

function UI.info(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout })
end

-- Action sheet: items = { {text=, cb=}, ... }
function UI.sheet(title, items)
    local d
    local rows = {}
    for _, it in ipairs(items) do
        table.insert(rows, {{ text = it.text, callback = function() UIManager:close(d); if it.cb then it.cb() end end }})
    end
    table.insert(rows, {{ text = "Cancel", callback = function() UIManager:close(d) end }})
    d = ButtonDialog:new{ title = title, title_align = "center", buttons = rows }
    UIManager:show(d)
    return d
end

-- Settings helper
function UI.settings(KT, app, file)
    local LuaSettings = require("luasettings")
    return LuaSettings:open(KT.dataDir(app) .. "/" .. (file or "state.lua"))
end

-- Pager footer row: [<] page/total [>]
function UI.pager(w, h, page, total, on_page)
    local bw = 150
    return UI.hrow({
        UI.btn{ text = "<", w = bw, h = h, size = 32, enabled = page > 1, cb = function() on_page(page - 1) end },
        CenterContainer:new{ dimen = Geom:new{ w = w - 2 * bw - 40, h = h }, UI.text(page .. " / " .. total, 28) },
        UI.btn{ text = ">", w = bw, h = h, size = 32, enabled = page < total, cb = function() on_page(page + 1) end },
    }, 0)
end

return UI
