-- kobotools: Doom. The game is a native program (kt-doom, doomgeneric + FBInk). The Claude Apps
-- launcher session runs native.sh directly when its script knows about native apps; when KOReader
-- opens the app instead (older launcher script), we run native.sh from here: KOReader blocks while
-- kt-doom draws and grabs the touch panel (EVIOCGRAB, so KOReader sees no taps), then repaints.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_file = debug.getinfo(1, "S").source:match("^@(.*)$") or ""

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.doom = function(on_close)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    local dir = plugin_file:match("^(.*)/[^/]*$") or "."
    local Device = require("device")
    if not Device:isKobo() then
        UIManager:show(InfoMessage:new{ text = "Doom only runs on the Kobo.", dismiss_callback = on_close })
        return
    end
    UIManager:scheduleIn(0.2, function()
        local kodir = os.getenv("KOREADER_DIR") or (dir:match("^(.*)/plugins$") or "")
        local rc = os.execute("KOREADER_DIR='" .. kodir .. "' sh '" .. dir .. "/native.sh' >>/mnt/onboard/.adds/kobotools/doom.log 2>&1")
        UIManager:setDirty("all", "full")
        on_close()
        if rc ~= 0 and rc ~= true then
            UIManager:show(InfoMessage:new{ text = "Doom stopped (code " .. tostring(rc) .. ").\nLog: .adds/kobotools/doom.log" })
        end
    end)
end

return WidgetContainer:extend{ name = "kt_doom", is_doc_only = false }
