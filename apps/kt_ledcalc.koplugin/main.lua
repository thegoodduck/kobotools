-- LED Resistor: Pick the series resistor for an LED: supply voltage, LED colour and current; nearest standard value
-- The app itself is in app.lua, read the first time it is opened, so KOReader doesn't parse
-- every app at each start (see tools/stubify-apps.py).
local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
if dir:sub(1, 1) ~= "/" then dir = require("libs/libkoreader-lfs").currentdir() .. "/" .. dir end
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ledcalc = function(...) return dofile(dir .. "/app.lua")(...) end
return require("ui/widget/container/widgetcontainer"):extend{ name = "kt_ledcalc", is_doc_only = false }
