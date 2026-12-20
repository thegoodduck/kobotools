-- Shared native video engine for kobotools apps (module ktvideo.lua + bin/ktvdec). Not an app itself.
-- Apps use it with: local ok, V = pcall(require, "ktvideo")
return require("ui/widget/container/widgetcontainer"):extend{ name = "kt_video", is_doc_only = false }
