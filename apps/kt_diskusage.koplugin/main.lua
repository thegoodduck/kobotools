-- Disk Usage: Which folders take the most space on the Kobo
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.diskusage = function(on_close)
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local root = lfs.attributes("/mnt/onboard", "mode") == "directory" and "/mnt/onboard" or (os.getenv("HOME") or "/")
    local function human(n)
        if n < 1048576 then return string.format("%.0f KB", n / 1024) elseif n < 1073741824 then return string.format("%.1f MB", n / 1048576) end
        return string.format("%.2f GB", n / 1073741824)
    end
    local function size(p, depth, budget)
        local total, count = 0, 0
        local ok = pcall(function()
            for f in lfs.dir(p) do
                if f ~= "." and f ~= ".." then
                    budget.n = budget.n - 1
                    if budget.n < 0 then return end
                    local q = p .. "/" .. f
                    local a = lfs.attributes(q)
                    if a then
                        if a.mode == "directory" then
                            if depth < 12 and a.mode ~= "link" then local s, c = size(q, depth + 1, budget); total = total + s; count = count + c end
                        else total = total + (a.size or 0); count = count + 1 end
                    end
                end
            end
        end)
        return total, count
    end
    local m
    local function scan(dir)
        K.work("Measuring " .. dir .. "…", function()
            local rows, budget = {}, { n = 60000 }
            local all = 0
            for f in lfs.dir(dir) do
                if f ~= "." and f ~= ".." then
                    local q = dir .. "/" .. f
                    local a = lfs.attributes(q)
                    if a then
                        local s, c = 0, 1
                        if a.mode == "directory" then s, c = size(q, 1, budget) else s = a.size or 0 end
                        rows[#rows + 1] = { f, s, c, a.mode == "directory" }
                        all = all + s
                    end
                end
            end
            table.sort(rows, function(a, b) return a[2] > b[2] end)
            return rows, all
        end, function(rows, all)
            local items = {}
            if dir ~= root then items[1] = { text = "⬆ up", callback = function() scan(dir:match("^(.*)/[^/]*$")) end } end
            for _, r in ipairs(rows) do
                local pct = all > 0 and math.floor(r[2] / all * 100) or 0
                local bar = string.rep("█", math.floor(pct / 5)) .. string.rep("░", 20 - math.floor(pct / 5))
                items[#items + 1] = { text = (r[4] and "📁 " or "") .. r[1] .. "\n" .. bar .. " " .. pct .. "%", mandatory = human(r[2]),
                    callback = function() if r[4] then scan(dir .. "/" .. r[1]) end end }
            end
            local title = dir .. " — " .. human(all)
            if m then K.refill(m, title, items) else m = K.menu{ title = title, items = items, on_close = on_close, per_page = 8, multiline = true } end
        end)
    end
    scan(root)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_diskusage", is_doc_only = false }
