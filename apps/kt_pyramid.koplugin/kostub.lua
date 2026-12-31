-- Test stand-in for the KOReader modules that Pyramid and Golf (own UI kit, no ktkit) load, so their
-- rules can be driven from plain LuaJIT: open(app, store) -> A with A.tap(x, y), A.press(label), A.game().
local M = {}
local function class()
    local C = {}
    C.__index = C
    function C:new(o) o = o or {}; return setmetatable(o, C) end
    function C:extend(o) o = o or {}; o.__index = o; return setmetatable(o, { __index = C }) end
    setmetatable(C, { __index = function() return function() return { w = 10, h = 10 } end end })
    return C
end
function M.open(app, store)
    local A = { store = store or {}, inputs = {}, buttons = {} }
    local mods = {}
    mods["ffi/blitbuffer"] = setmetatable({ ColorRGB32 = function() return 0 end }, { __index = function() return 0 end })
    local Button = class()
    function Button:new(o) o = setmetatable(o or {}, Button); A.buttons[#A.buttons + 1] = o; o.frame = {}; return o end
    mods["ui/widget/button"] = Button
    local Input = class()
    function Input:new(o) o = setmetatable(o or {}, Input); A.inputs[#A.inputs + 1] = o; return o end
    mods["ui/widget/container/inputcontainer"] = Input
    for _, n in ipairs({ "ui/widget/container/centercontainer", "ui/widget/container/framecontainer", "ui/geometry",
        "ui/gesturerange", "ui/widget/horizontalgroup", "ui/widget/horizontalspan", "ui/widget/textwidget",
        "ui/widget/verticalgroup", "ui/widget/verticalspan", "ui/widget/container/widgetcontainer", "ui/font" }) do
        mods[n] = class()
    end
    local TW = class()
    function TW:setText(t) A.status = t end
    mods["ui/widget/textwidget"] = TW
    mods["device"] = { screen = { getWidth = function() return 1072 end, getHeight = function() return 1448 end,
        scaleBySize = function(_, x) return x end, getSize = function() return { w = 1072, h = 1448 } end } }
    mods["ui/uimanager"] = { show = function(_, w) A.root = w end, close = function() A.closed = true end,
        setDirty = function() end, scheduleIn = function() end }
    mods["luasettings"] = { open = function(_, path)
        A.store[path] = A.store[path] or {}
        local d = A.store[path]
        A.data = d
        return { readSetting = function(_, k) return d[k] end, saveSetting = function(_, k, v) d[k] = v end,
            delSetting = function(_, k) d[k] = nil end, flush = function() end }
    end }
    mods["kt_common"] = { dataDir = function(n) return "/data/" .. n end }
    local saved = {}
    for k, v in pairs(mods) do saved[k] = package.loaded[k]; package.loaded[k] = v end
    local fn = assert(loadfile("apps/kt_" .. app .. ".koplugin/app.lua"))
    local ok, e = pcall(function() fn()(function() A.closed = true end) end)
    for k in pairs(mods) do package.loaded[k] = saved[k] end
    assert(ok, e)
    for _, b in ipairs(A.inputs) do if b.onTapBoard and b ~= A.root then A.board = b end end
    function A.tap(x, y) A.board:onTapBoard(nil, { pos = { x = x, y = y } }) end
    function A.press(pat)
        for _, b in ipairs(A.buttons) do if b.text and b.text:find(pat) then b.callback(); return true end end
        error("no button " .. pat)
    end
    function A.game() return A.data.game end
    return A
end
return M
