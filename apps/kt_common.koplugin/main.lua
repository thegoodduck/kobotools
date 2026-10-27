-- kobotools launcher hook. If KOReader was started with KT_APP=<name>,
-- open that app once the UI is up; closing the app quits KOReader (back to Nickel).
local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")

local KT = WidgetContainer:extend{
    name = "kt_common",
    is_doc_only = false,
}

-- Registry shared by all kobotools plugins: app name -> function(on_close) that shows the app.
-- Global so plugins loading before this one (alphabetical order) can register too:
--   _G.KT_APPS = _G.KT_APPS or {}; KT_APPS.myapp = function(on_close) ... end
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
KT.apps = _G.KT_APPS
local launched = false

function KT.register(name, open_fn)
    KT.apps[name] = open_fn
end

-- Per-app persistent data directory on the user partition.
function KT.dataDir(app)
    local base = "/mnt/onboard/.kobotools"
    if lfs.attributes("/mnt/onboard", "mode") ~= "directory" then
        base = DataStorage:getDataDir() .. "/kobotools" -- emulator
    end
    for _, d in ipairs({ base, base .. "/" .. app }) do
        if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    end
    return base .. "/" .. app
end

function KT.exitToNickel()
    UIManager:quit()
end

function KT:init()
    local app = os.getenv("KT_APP")
    if launched or not app or app == "" then return end
    launched = true
    UIManager:nextTick(function()
        local open_fn = KT.apps[app]
        if not open_fn then
            UIManager:show(InfoMessage:new{ text = "kobotools: unknown app '" .. app .. "'" })
            return
        end
        open_fn(KT.exitToNickel)
    end)
end

-- Built-in smoke-test app, proves the NickelMenu -> KOReader -> app -> Nickel path.
KT.register("hello", function(on_close)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = "kobotools is working!\n\nData dir: " .. KT.dataDir("hello"),
        ok_text = "Exit to Nickel",
        cancel_text = "Stay in KOReader",
        ok_callback = on_close,
    })
end)

package.loaded["kt_common"] = KT
return KT
