-- Package Search: Look up software packages on npm, PyPI and crates.io: versions, downloads, licences
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.packages = function(on_close)
    local K = require("ktkit")
    local st = K.settings("packages")
    local reg = st:readSetting("reg", 1)
    local REGS = { "npm (JavaScript)", "PyPI (Python)", "crates.io (Rust)" }
    local m
    local build
    local function show(title, text, url)
        K.choose(title, { "Details", "Open project page in Lite Web" }, function(i) if i == 1 then K.viewer(title, text, { font_size = 26 }) else K.web(url) end end)
    end
    local function search(q)
        st:saveSetting("q", q); st:flush()
        K.work("Searching…", function()
            if reg == 1 then return K.getJSON("https://registry.npmjs.org/-/v1/search?size=30&text=" .. K.urlencode(q))
            elseif reg == 2 then return K.getJSON("https://pypi.org/pypi/" .. K.urlencode(q) .. "/json")
            else return K.getJSON("https://crates.io/api/v1/crates?per_page=30&q=" .. K.urlencode(q), { ["User-Agent"] = "kobotools (KOReader app)" }) end
        end, function(d)
            local items = {}
            if reg == 1 then
                for _, o in ipairs(d and d.objects or {}) do
                    local p = o.package
                    items[#items + 1] = { text = p.name, mandatory = p.version, callback = function()
                        show(p.name, string.format("%s\n\nVersion %s · updated %s\nWeekly downloads: %s\nPublisher: %s\nKeywords: %s", p.description or "", p.version or "?", (p.date or o.updated or ""):sub(1, 10), tostring(o.downloads and o.downloads.weekly or "?"), p.publisher and p.publisher.username or "?", table.concat(p.keywords or {}, ", ")), p.links and (p.links.homepage or p.links.npm) or ("https://www.npmjs.com/package/" .. p.name))
                    end }
                end
            elseif reg == 2 then
                local info = d and d.info
                if info then
                    local rel = {}
                    for v in pairs(d.releases or {}) do rel[#rel + 1] = v end
                    items[#items + 1] = { text = info.name, mandatory = info.version, callback = function()
                        show(info.name, string.format("%s\n\nVersion %s · %d releases\nRequires Python %s\nLicense: %s\nAuthor: %s\n\n%s", info.summary or "", info.version or "?", #rel, info.requires_python or "?", (info.license or "?"):sub(1, 60), info.author or info.author_email or "?", K.strip(info.description or ""):sub(1, 3000)), info.project_url or ("https://pypi.org/project/" .. info.name))
                    end }
                end
            else
                for _, c in ipairs(d and d.crates or {}) do
                    items[#items + 1] = { text = c.name, mandatory = c.max_version or c.newest_version, callback = function()
                        show(c.name, string.format("%s\n\nVersion %s\nDownloads: %s (recent %s)\nUpdated %s", c.description or "", c.max_version or "?", tostring(c.downloads), tostring(c.recent_downloads), (c.updated_at or ""):sub(1, 10)), c.repository or ("https://crates.io/crates/" .. c.name))
                    end }
                end
            end
            if #items == 0 then items[1] = { text = reg == 2 and "PyPI needs the exact package name" or "No packages found" } end
            table.insert(items, 1, { text = "← Back", callback = function() build() end })
            K.refill(m, REGS[reg] .. ": " .. q, items)
        end)
    end
    build = function()
        local items = {
            { text = "Registry: " .. REGS[reg], callback = function() K.choose("Registry", REGS, function(i) reg = i; st:saveSetting("reg", i); st:flush(); build() end) end },
            { text = "⌕ Search…", callback = function() K.input(reg == 2 and "Exact PyPI package name" or "Search packages", "", function(t) if t ~= "" then search(t) end end, st:readSetting("q", "")) end },
        }
        for _, q in ipairs(reg == 1 and { "react", "lodash", "express", "vite" } or (reg == 2 and { "requests", "numpy", "flask", "rich" } or { "serde", "tokio", "clap", "rand" })) do items[#items + 1] = { text = q, callback = function() search(q) end } end
        if m then K.refill(m, "Package Search", items) else m = K.menu{ title = "Package Search", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_packages", is_doc_only = false }
