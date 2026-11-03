-- GitHub Trending: The most-starred new repositories this week, by language, with README in Lite Web
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ghtrending = function(on_close)
    local K = require("ktkit")
    local st = K.settings("ghtrending")
    local lang = st:readSetting("lang", "")
    local days = st:readSetting("days", 7)
    local m
    local load
    load = function()
        local since = K.ymd(K.dayNum(K.today()) - days)
        local q = "created:>" .. since .. (lang ~= "" and (" language:" .. lang) or "")
        K.work("Asking GitHub…", function() return K.getJSON("https://api.github.com/search/repositories?sort=stars&order=desc&per_page=40&q=" .. K.urlencode(q), { Accept = "application/vnd.github+json" }) end, function(d)
            local items = {
                { text = "Language: " .. (lang ~= "" and lang or "any"), callback = function() local L = { "", "Python", "JavaScript", "TypeScript", "Rust", "Go", "C", "C++", "Lua", "Java", "Swift", "Kotlin", "Zig" }
                    local o = {} for i, l in ipairs(L) do o[i] = l ~= "" and l or "Any language" end K.choose("Language", o, function(i) lang = L[i]; st:saveSetting("lang", lang); st:flush(); load() end) end },
                { text = "Period: last " .. days .. " days", callback = function() K.choose("Created in the last…", { "1 day", "7 days", "30 days" }, function(i) days = ({ 1, 7, 30 })[i]; st:saveSetting("days", days); st:flush(); load() end) end },
            }
            for _, r in ipairs(d and d.items or {}) do
                items[#items + 1] = { text = r.full_name, mandatory = "★" .. tostring(r.stargazers_count or 0), callback = function()
                    K.choose(r.full_name, { "Details", "Open in Lite Web" }, function(i)
                        if i == 1 then K.viewer(r.full_name, string.format("%s\n\n★ %s · forks %s · %s\nLicense: %s\nCreated %s\n\n%s", r.description or "(no description)", tostring(r.stargazers_count), tostring(r.forks_count), r.language or "?", r.license and r.license.spdx_id or "none", (r.created_at or ""):sub(1, 10), r.html_url), { font_size = 26 })
                        else K.web(r.html_url) end
                    end)
                end }
            end
            if #items == 2 then items[#items + 1] = { text = d and d.message or "No results (GitHub allows ~10 searches a minute)" } end
            K.refill(m, "GitHub Trending", items)
        end)
    end
    m = K.menu{ title = "GitHub Trending", items = { { text = "Loading…" } }, on_close = on_close }
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ghtrending", is_doc_only = false }
