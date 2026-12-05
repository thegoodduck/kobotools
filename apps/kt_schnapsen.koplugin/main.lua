-- Schnapsen: Sixty-six for two with 20 cards; marriages, trump jack swap, closing the talon
-- The app itself is in app.lua, read the first time it is opened, so KOReader doesn't parse
-- every app at each start (see tools/stubify-apps.py).
local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
if dir:sub(1, 1) ~= "/" then dir = require("libs/libkoreader-lfs").currentdir() .. "/" .. dir end
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.schnapsen = function(...) return dofile(dir .. "/app.lua")(...) end
return require("ui/widget/container/widgetcontainer"):extend{ name = "kt_schnapsen", is_doc_only = false }
