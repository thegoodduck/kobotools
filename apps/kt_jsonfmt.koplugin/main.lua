-- JSON Formatter: Validate and pretty-print JSON, show structure, keys and types
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.jsonfmt = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "jsonfmt", title = "JSON Formatter", on_close = on_close, mono = true,
        inputs = { { key = "j", label = "JSON", default = '{"name":"Kobo","colour":true,"apps":[1,2,3]}', multiline = true } },
        compute = function(v)
            local json = require("json")
            local ok, data = pcall(json.decode, v.j or "")
            if not ok then return { { "Invalid JSON", tostring(data):gsub("^.-:%d+: ", "") } } end
            local lines = {}
            local function dump(x, ind)
                local pad = string.rep("  ", ind)
                if type(x) == "table" then
                    local isArr = #x > 0 or next(x) == nil
                    local keys = {}
                    if isArr then for i = 1, #x do keys[i] = i end else for k in pairs(x) do keys[#keys + 1] = k end table.sort(keys, function(a, b) return tostring(a) < tostring(b) end) end
                    local open, close = isArr and "[" or "{", isArr and "]" or "}"
                    local parts = {}
                    for _, k in ipairs(keys) do parts[#parts + 1] = pad .. "  " .. (isArr and "" or ('"' .. tostring(k) .. '": ')) .. dump(x[k], ind + 1) end
                    return open .. "\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. close
                elseif type(x) == "string" then return '"' .. x:gsub('"', '\\"') .. '"'
                elseif type(x) == "function" or type(x) == "userdata" then return "null"
                else return tostring(x) end
            end
            local pretty = dump(data, 0)
            local nkeys = 0
            local function count(x) if type(x) == "table" then for _, vv in pairs(x) do nkeys = nkeys + 1; count(vv) end end end
            count(data)
            return { { "Valid", "yes" }, { "Top-level type", (type(data) == "table" and (#data > 0 and "array" or "object")) or type(data) }, { "Total values", nkeys },
                { "Pretty", pretty }, { "Minified size", #(v.j or ""):gsub("%s", "") .. " chars" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_jsonfmt", is_doc_only = false }
