-- kobotools "All Apps" launcher: a full-screen list of every app, grouped by category.
-- Closing an app returns here; closing the launcher quits KOReader (back to Nickel).
local Menu = require("ui/widget/menu")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local function catalogue()
    local dir = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
    local ok, apps = pcall(dofile, dir .. "apps.lua")
    if not ok or type(apps) ~= "table" then apps = {} end
    -- Apps registered but missing from the catalogue still show up, by name.
    local listed = {}
    for _, a in ipairs(apps) do listed[a.name] = true end
    for name in pairs(rawget(_G, "KT_APPS") or {}) do
        if not listed[name] and name ~= "apps" and name ~= "hello" then
            table.insert(apps, { name = name, label = name, desc = "", cat = "Other" })
        end
    end
    table.sort(apps, function(a, b)
        if a.cat ~= b.cat then return a.cat < b.cat end
        return a.label:lower() < b.label:lower()
    end)
    return apps
end

local function openLauncher(on_close)
    local menu
    local opened_app = false
    local items = {}
    local last_cat
    for _, app in ipairs(catalogue()) do
        if app.cat ~= last_cat then
            table.insert(items, { text = "— " .. app.cat .. " —", dim = true, select_enabled = false })
            last_cat = app.cat
        end
        table.insert(items, {
            -- Descriptions are too long for Menu's right-hand "mandatory" column at 300 dpi.
            text = app.label,
            callback = function()
                local open_fn = (rawget(_G, "KT_APPS") or {})[app.name]
                if not open_fn then return end
                -- Menu calls close_callback right after an item's callback; don't quit then.
                opened_app = true
                UIManager:close(menu)
                -- Coming back from an app reopens the launcher instead of quitting.
                open_fn(function() openLauncher(on_close) end)
            end,
        })
    end
    menu = Menu:new{
        title = "Claude Apps",
        item_table = items,
        covers_fullscreen = true,
        is_borderless = true,
        is_popout = false,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        items_per_page = 12,
        close_callback = function()
            if opened_app then return end
            UIManager:close(menu)
            on_close()
        end,
    }
    UIManager:show(menu)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.apps = openLauncher

return WidgetContainer:extend{
    name = "kt_apps",
    is_doc_only = false,
}
