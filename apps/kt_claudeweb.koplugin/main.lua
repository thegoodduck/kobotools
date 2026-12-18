-- kobotools: Claude. claude.ai in the bundled Chromium (the Chromium app's engine and browser code),
-- signed in with the person's own Claude account, so a Pro plan works without an API key.
-- The code lives in apps/kt_chromium.koplugin/main.lua ("Claude app" section); this plugin only opens it.
local WidgetContainer = require("ui/widget/container/widgetcontainer")

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.claudeweb = function(on_close)
    local open = rawget(_G, "KT_CHROMIUM_CLAUDE")
    if open then return open(on_close) end
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{
        text = "Claude runs on the Chromium app's engine, which isn't installed.\nInstall kobotools again with ./install.sh.",
        timeout = 8,
    })
    if on_close then UIManager:scheduleIn(8, on_close) end
end

return WidgetContainer:extend{ name = "kt_claudeweb", is_doc_only = false }
