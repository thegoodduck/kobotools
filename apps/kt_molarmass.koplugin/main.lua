-- Molar Mass: Molar mass of any chemical formula (H2O, Ca(OH)2, C6H12O6) with mass percentages
-- The app itself is in app.lua, read the first time it is opened, so KOReader doesn't parse
-- every app at each start (see tools/stubify-apps.py).
local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
if dir:sub(1, 1) ~= "/" then dir = require("libs/libkoreader-lfs").currentdir() .. "/" .. dir end
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.molarmass = function(...) return dofile(dir .. "/app.lua")(...) end
return require("ui/widget/container/widgetcontainer"):extend{ name = "kt_molarmass", is_doc_only = false }
