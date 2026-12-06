-- kobotools: Doom. The game is a native program (kt-doom, doomgeneric + FBInk) that the Claude Apps
-- launcher session runs directly instead of KOReader (it sees native.sh in this folder). This stub
-- only exists so the launcher lists the app; if KOReader is asked to open it anyway, say how to play.
local WidgetContainer = require("ui/widget/container/widgetcontainer")

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.doom = function(on_close)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{
        text = "Doom runs outside KOReader: open it from the Claude Apps launcher.",
        dismiss_callback = function() on_close() end,
    })
end

return WidgetContainer:extend{ name = "kt_doom", is_doc_only = false }
