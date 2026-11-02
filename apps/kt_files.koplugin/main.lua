-- File Browser: Browse the Kobo's storage, view text files, sizes and dates
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.files = function(on_close)
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local start = lfs.attributes("/mnt/onboard", "mode") == "directory" and "/mnt/onboard" or (os.getenv("HOME") or "/")
    local function human(n)
        if n < 1024 then return n .. " B" elseif n < 1048576 then return string.format("%.1f KB", n / 1024) elseif n < 1073741824 then return string.format("%.1f MB", n / 1048576) end
        return string.format("%.2f GB", n / 1073741824)
    end
    local m
    local function open(dir)
        local dirs, files = {}, {}
        local ok = pcall(function()
            for f in lfs.dir(dir) do
                if f ~= "." and f ~= ".." then
                    local p = dir .. "/" .. f
                    local a = lfs.attributes(p)
                    if a then if a.mode == "directory" then dirs[#dirs + 1] = { f, a } else files[#files + 1] = { f, a } end end
                end
            end
        end)
        if not ok then K.info("Cannot open " .. dir) return end
        table.sort(dirs, function(a, b) return a[1]:lower() < b[1]:lower() end)
        table.sort(files, function(a, b) return a[1]:lower() < b[1]:lower() end)
        local items = {}
        if dir ~= "/" then items[1] = { text = "⬆ ..", callback = function() open(dir:match("^(.*)/[^/]*$") ~= "" and dir:match("^(.*)/[^/]*$") or "/") end } end
        for _, d in ipairs(dirs) do items[#items + 1] = { text = "📁 " .. d[1], callback = function() open((dir == "/" and "" or dir) .. "/" .. d[1]) end } end
        for _, f in ipairs(files) do
            local p = (dir == "/" and "" or dir) .. "/" .. f[1]
            items[#items + 1] = { text = f[1], mandatory = human(f[2].size), callback = function()
                local info = string.format("%s\n\nSize: %s (%d bytes)\nModified: %s", p, human(f[2].size), f[2].size, os.date("%Y-%m-%d %H:%M", f[2].modification))
                local ext = f[1]:lower():match("%.(%w+)$") or ""
                local textlike = ({ txt = 1, md = 1, lua = 1, log = 1, sh = 1, conf = 1, ini = 1, csv = 1, json = 1, xml = 1, html = 1, cfg = 1 })[ext]
                if textlike or f[2].size < 64 * 1024 then
                    K.choose(f[1], { "View as text", "Info" }, function(i)
                        if i == 1 then
                            local fh = io.open(p, "rb")
                            if not fh then K.info("Cannot read") return end
                            local data = fh:read(200000) or ""
                            fh:close()
                            if data:find("%z") then data = "(binary file)" end
                            K.viewer(f[1], data, { mono = true, font_size = 20 })
                        else K.viewer("Info", info) end
                    end)
                else K.viewer("Info", info) end
            end }
        end
        if #items == 0 then items[1] = { text = "(empty)" } end
        local title = dir .. "  (" .. #dirs .. " folders, " .. #files .. " files)"
        if m then K.refill(m, title, items) else m = K.menu{ title = title, items = items, on_close = on_close, per_page = 12 } end
    end
    open(start)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_files", is_doc_only = false }
