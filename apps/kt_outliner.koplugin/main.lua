-- Outliner: Hierarchical notes: nested bullet outlines you can expand and collapse
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.outliner = function(on_close)
    local K = require("ktkit")
    local st = K.settings("outliner")
    local root = st:readSetting("root") or { t = "Outline", kids = { { t = "Ideas", kids = {} }, { t = "Projects", kids = {} } } }
    local m
    local function save() st:saveSetting("root", root); st:flush() end
    local function count(n) local c = 0 for _, k in ipairs(n.kids or {}) do c = c + 1 + count(k) end return c end
    local function export(n, depth, out)
        for _, k in ipairs(n.kids or {}) do out[#out + 1] = string.rep("    ", depth) .. "• " .. k.t; export(k, depth + 1, out) end
        return out
    end
    local open
    open = function(node, path)
        local items = {}
        for i, k in ipairs(node.kids) do
            local n = count(k)
            items[#items + 1] = { text = (n > 0 and "▸ " or "• ") .. k.t, mandatory = n > 0 and tostring(n) or nil, callback = function()
                k.kids = k.kids or {}
                local p2 = {} for _, x in ipairs(path) do p2[#p2 + 1] = x end
                p2[#p2 + 1] = k
                open(k, p2)
            end, hold_callback = function()
                K.choose(k.t, { "Rename", "Move up", "Move down", "Delete (with children)" }, function(a)
                    if a == 1 then K.input("Rename", "", function(t) k.t = t; save(); open(node, path) end, k.t)
                    elseif a == 2 and i > 1 then node.kids[i], node.kids[i - 1] = node.kids[i - 1], node.kids[i]; save(); open(node, path)
                    elseif a == 3 and i < #node.kids then node.kids[i], node.kids[i + 1] = node.kids[i + 1], node.kids[i]; save(); open(node, path)
                    elseif a == 4 then K.confirm("Delete " .. k.t .. " and " .. count(k) .. " children?", function() table.remove(node.kids, i); save(); open(node, path) end) end
                end)
            end }
        end
        items[#items + 1] = { text = "＋ Add item here", callback = function() K.input("New item", "", function(t) if t ~= "" then node.kids[#node.kids + 1] = { t = t, kids = {} }; save(); open(node, path) end end) end }
        if #path > 1 then items[#items + 1] = { text = "⬆ Up to " .. path[#path - 1].t, callback = function() local p2 = {} for i = 1, #path - 1 do p2[i] = path[i] end open(path[#path - 1], p2) end } end
        items[#items + 1] = { text = "Export as text", callback = function() K.viewer(node.t, table.concat(export(node, 0, {}), "\n")) end }
        local crumbs = {} for _, p in ipairs(path) do crumbs[#crumbs + 1] = p.t end
        local title = table.concat(crumbs, " › ") .. "  (hold item = edit)"
        if m then K.refill(m, title, items) else m = K.menu{ title = title, items = items, on_close = on_close, per_page = 12 } end
    end
    open(root, { root })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_outliner", is_doc_only = false }
