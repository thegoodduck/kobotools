-- A tiny app for ktmock's own self-test (tools/ktmock/selftest.sh); never installed on the Kobo.
-- A full-screen swipe catcher holds a tap board and a row of buttons, like ktkit's K.game with on_swipe.
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ConfirmBox = require("ui/widget/confirmbox")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local WidgetContainer = require("ui/widget/container/widgetcontainer")

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mocktest = function(on_close)
    local S = { taps = {}, swipes = 0, holds = 0, moves = 0, ticks = {}, confirmed = 0, leaks = 0, dismissed = 0 }
    _G.KT_MOCKTEST = S -- the test script reads it
    local board = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = 800, h = 600 } }
    board.ges_events = { TapB = { GestureRange:new{ ges = "tap", range = function() return board.dimen end } } }
    function board:getSize() return Geom:new{ w = 800, h = 600 } end
    function board:paintTo(bb, x, y) self.dimen.x, self.dimen.y = x, y bb:paintRect(x, y, 800, 600, Blitbuffer.COLOR_LIGHT_GRAY) end
    function board:onTapB(_, ges) S.taps[#S.taps + 1] = { ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y } return true end

    -- a computer opponent: five moves in a row, half a second apart
    local function aiMove()
        S.moves = S.moves + 1
        if S.moves % 5 ~= 0 then UIManager:scheduleIn(0.5, aiMove) end
    end
    -- a clock that ticks every 60 s and remembers the time it saw
    local function tick()
        S.ticks[#S.ticks + 1] = os.time()
        UIManager:scheduleIn(60, tick)
    end
    -- a leak: each run schedules two more
    local function leak()
        S.leaks = S.leaks + 1
        UIManager:scheduleIn(1, leak) UIManager:scheduleIn(1, leak)
    end
    local root
    local row = HorizontalGroup:new{
        Button:new{ text = "AI", width = 150, callback = function() UIManager:scheduleIn(0.5, aiMove) end },
        Button:new{ text = "Clock", width = 150, callback = function() tick() end },
        Button:new{ text = "Ask", width = 150, callback = function()
            UIManager:show(ConfirmBox:new{ text = "Sure?", ok_callback = function() S.confirmed = S.confirmed + 1 end })
        end },
        Button:new{ text = "Note", width = 150, callback = function()
            UIManager:show(InfoMessage:new{ text = "Saved", timeout = 3 })
        end },
        Button:new{ text = "Info", width = 150, callback = function()
            UIManager:show(InfoMessage:new{ text = "Read me", dismiss_callback = function() S.dismissed = S.dismissed + 1 end })
        end },
        Button:new{ text = "Leak", width = 150, callback = function() leak() end },
        Button:new{ text = "Exit", width = 150, callback = function() UIManager:close(root) on_close() end },
    }
    root = InputContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = 1072, h = 1448 },
        FrameContainer:new{ bordersize = 0, padding = 0, width = 1072, height = 1448, VerticalGroup:new{ board, row } },
    }
    root.ges_events = { Swipe = { GestureRange:new{ ges = "swipe", range = root.dimen } } }
    function root:onSwipe() S.swipes = S.swipes + 1 return true end
    UIManager:show(root)
end
return WidgetContainer:extend{ name = "kt_mocktest", is_doc_only = false }
