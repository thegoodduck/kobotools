-- Text Tools: Sort lines, remove duplicates, change case, trim, number and reverse text
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.texttools = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "texttools", title = "Text Tools", on_close = on_close,
        inputs = { { key = "t", label = "Text (one item per line)", default = "banana\napple\ncherry\napple\n  date  ", multiline = true } },
        compute = function(v)
            local lines = {}
            for l in ((v.t or "") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
            if lines[#lines] == "" then lines[#lines] = nil end
            local trimmed, seen, uniq = {}, {}, {}
            for i, l in ipairs(lines) do trimmed[i] = l:gsub("^%s+", ""):gsub("%s+$", ""); if not seen[trimmed[i]] then seen[trimmed[i]] = true; uniq[#uniq + 1] = trimmed[i] end end
            local sorted = K.copy(trimmed); table.sort(sorted, function(a, b) return a:lower() < b:lower() end)
            local rev = {} for i = #trimmed, 1, -1 do rev[#rev + 1] = trimmed[i] end
            local numbered = {} for i, l in ipairs(trimmed) do numbered[i] = i .. ". " .. l end
            local title = (v.t or ""):gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b:lower() end)
            return { { "Sorted A→Z", table.concat(sorted, "\n") }, { "Unique (" .. #uniq .. ")", table.concat(uniq, "\n") }, { "Reversed order", table.concat(rev, "\n") },
                { "Numbered", table.concat(numbered, "\n") }, { "UPPER CASE", (v.t or ""):upper() }, { "Title Case", title }, { "Trimmed, joined", table.concat(trimmed, ", ") },
                { "Lines", #lines } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_texttools", is_doc_only = false }
