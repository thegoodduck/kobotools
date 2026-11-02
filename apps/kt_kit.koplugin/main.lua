-- Shared UI kit for kobotools apps (module ktkit.lua). Not an app itself.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ok, K = pcall(require, "ktkit")
if ok then package.loaded["ktkit"] = K end
return WidgetContainer:extend{ name = "kt_kit", is_doc_only = false }
