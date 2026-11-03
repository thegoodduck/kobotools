-- Service Status: Is it down? Live status of GitHub, Cloudflare, Discord, Reddit, Dropbox and more
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.statuspage = function(on_close)
    local K = require("ktkit")
    local SERVICES = { { "GitHub", "https://www.githubstatus.com" }, { "Cloudflare", "https://www.cloudflarestatus.com" }, { "Discord", "https://discordstatus.com" },
        { "Reddit", "https://www.redditstatus.com" }, { "Dropbox", "https://status.dropbox.com" }, { "Zoom", "https://status.zoom.us" }, { "Atlassian", "https://status.atlassian.com" },
        { "Twilio", "https://status.twilio.com" }, { "DigitalOcean", "https://status.digitalocean.com" }, { "Notion", "https://status.notion.so" }, { "OpenAI", "https://status.openai.com" }, { "Anthropic", "https://status.anthropic.com" } }
    local m = K.menu{ title = "Service Status", items = { { text = "Checking…" } }, on_close = on_close }
    local check
    check = function()
        K.work("Checking " .. #SERVICES .. " services…", function()
            local res = {}
            for i, s in ipairs(SERVICES) do
                local d = K.getJSON(s[2] .. "/api/v2/summary.json")
                res[i] = d
            end
            return res
        end, function(res)
            local items = { { text = "↻ Check again (" .. os.date("%H:%M") .. ")", callback = check } }
            for i, s in ipairs(SERVICES) do
                local d = res[i]
                local ind = d and d.status and d.status.indicator or "unknown"
                local desc = d and d.status and d.status.description or "could not reach status page"
                local mark = ind == "none" and "✓ " or (ind == "unknown" and "? " or "⚠ ")
                items[#items + 1] = { text = mark .. s[1], mandatory = desc, callback = function()
                    local t = { desc }
                    for _, c in ipairs(d and d.components or {}) do if not c.group then t[#t + 1] = (c.status == "operational" and "✓ " or "⚠ ") .. c.name .. " — " .. c.status end end
                    for _, inc in ipairs(d and d.incidents or {}) do t[#t + 1] = "\nINCIDENT: " .. (inc.name or "") .. " (" .. (inc.status or "") .. ")" end
                    K.viewer(s[1], table.concat(t, "\n"), { font_size = 24 })
                end }
            end
            K.refill(m, "Service Status", items)
        end)
    end
    check()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_statuspage", is_doc_only = false }
