-- Pattern Tester: Try Lua patterns (like regex) against text: matches, captures and gsub
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.luapattern = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "luapattern", title = "Pattern Tester", on_close = on_close, mono = true,
        inputs = { { key = "p", label = "Pattern", default = "(%a+)@(%a+)%.com" }, { key = "t", label = "Text", default = "mail alice@example.com or bob@test.com", multiline = true },
            { key = "r", label = "Replacement (for gsub)", default = "<%1 at %2>" } },
        compute = function(v)
            local p, t = v.p or "", v.t or ""
            local ok, err = pcall(string.find, t, p)
            if not ok then return { { "Pattern error", tostring(err):gsub("^.-: ", "") } } end
            local out, n = {}, 0
            local s = 1
            while n < 20 do
                local res = { t:find(p, s) }
                if not res[1] then break end
                n = n + 1
                local caps = {}
                for i = 3, #res do caps[#caps + 1] = tostring(res[i]) end
                out[#out + 1] = { "Match " .. n .. " @" .. res[1], t:sub(res[1], res[2]) .. (#caps > 0 and ("  → " .. table.concat(caps, " | ")) or "") }
                s = res[2] >= res[1] and res[2] + 1 or res[1] + 1
                if s > #t then break end
            end
            if n == 0 then out[1] = { "No match", "" } end
            local okg, g, cnt = pcall(string.gsub, t, p, v.r or "")
            out[#out + 1] = { "gsub result", okg and (g .. "  (" .. cnt .. " replaced)") or tostring(g) }
            out[#out + 1] = { "Cheat sheet", "%a letters %d digits %s space %w alnum %p punct . any * 0+ (longest) - 0+ (shortest) + 1+ ? 0/1 ^ start $ end [set] (capture) %b() balanced" }
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_luapattern", is_doc_only = false }
