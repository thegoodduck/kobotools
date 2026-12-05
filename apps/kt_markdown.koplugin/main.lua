-- Markdown Viewer: Read and write Markdown notes rendered with headings, lists and colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.markdown = function(on_close)
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local Screen = require("device").screen
    local dir = K.dataDir("markdown")
    local function md2html(md)
        local out, inList, inCode = {}, false, false
        local function inline(s)
            s = s:gsub("&", "&amp;"):gsub("<", "&lt;")
            s = s:gsub("`([^`]+)`", "<code>%1</code>"):gsub("%*%*(.-)%*%*", "<b>%1</b>"):gsub("__(.-)__", "<b>%1</b>"):gsub("%*(.-)%*", "<i>%1</i>")
            s = s:gsub("%[(.-)%]%((.-)%)", '<a href="%2">%1</a>')
            return s
        end
        for line in (md .. "\n"):gmatch("(.-)\n") do
            if line:find("^```") then inCode = not inCode; out[#out + 1] = inCode and "<pre>" or "</pre>"
            elseif inCode then out[#out + 1] = line:gsub("&", "&amp;"):gsub("<", "&lt;")
            else
                local lvl, text = line:match("^(#+)%s+(.*)")
                local item = line:match("^%s*[%-%*+]%s+(.*)") or line:match("^%s*%d+[%.)]%s+(.*)")
                if item then
                    if not inList then out[#out + 1] = "<ul>"; inList = true end
                    local box = item:match("^%[([ xX])%]%s*(.*)")
                    if box then item = (item:match("^%[[xX]%]") and "☑ " or "☐ ") .. item:gsub("^%[[ xX]%]%s*", "") end
                    out[#out + 1] = "<li>" .. inline(item) .. "</li>"
                else
                    if inList then out[#out + 1] = "</ul>"; inList = false end
                    if lvl then out[#out + 1] = string.format("<h%d>%s</h%d>", #lvl, inline(text), #lvl)
                    elseif line:find("^>") then out[#out + 1] = "<blockquote>" .. inline(line:gsub("^>%s*", "")) .. "</blockquote>"
                    elseif line:find("^%-%-%-+$") then out[#out + 1] = "<hr/>"
                    elseif line:find("%S") then out[#out + 1] = "<p>" .. inline(line) .. "</p>" end
                end
            end
        end
        if inList then out[#out + 1] = "</ul>" end
        return table.concat(out, "\n")
    end
    local CSS = [[ h1 { color: #b01010; } h2 { color: #1a44c8; } h3 { color: #107030; } code, pre { background-color: #eef; font-family: monospace; }
    blockquote { border-left: 4px solid #f08010; padding-left: 0.5em; color: #444; } a { color: #1a44c8; } ]]
    local function show(title, md)
        local HtmlBoxWidget = require("ui/widget/htmlboxwidget")
        local Geom = require("ui/geometry")
        local UIManager = require("ui/uimanager")
        local L = K.layout(1)
        local box
        local page = 1
        local G
        local function make(w, h)
            box = HtmlBoxWidget:new{ dimen = Geom:new{ w = w, h = h } }
            box:setContent(md2html(md), CSS, Screen:scaleBySize(18))
        end
        -- the status line is drawn before the board: set it whenever the page changes, not while painting
        local function pg() if box then G.set("Page " .. box.page_number .. " / " .. box.page_count) end end
        local function turn(d)
            if not box then return end
            local n = box.page_number + d
            if n < 1 or n > box.page_count then return end
            box:freeBb(); box:setPageNumber(n); pg(); G.redraw()
        end
        G = K.game{ title = title, color = K.C.teal, on_close = function() end, on_exit = function() if box then box:free() end end,
            paint = function(bb, x, y, w, h)
                if not box then make(w, h) end
                box:paintTo(bb, x, y)
            end,
            rows = { { { text = "◀ Page", callback = function() turn(-1) end },
                { text = "Page ▶", callback = function() turn(1) end } } } }
        if G.bw and G.bh then make(G.bw, G.bh); pg() end
        G.show()
    end
    local m
    local build
    build = function()
        local items = { { text = "＋ New note", callback = function() K.input("File name", "", function(n)
            if n == "" then return end
            n = n:gsub("[/\\]", "-"); if not n:find("%.md$") then n = n .. ".md" end
            K.input(n, "Markdown text", function(t) local f = io.open(dir .. "/" .. n, "w"); if f then f:write(t); f:close() end build() end, "# " .. n:gsub("%.md$", "") .. "\n\n", false, true)
        end) end },
            { text = "Markdown cheat sheet", callback = function() show("Cheat sheet", "# Heading 1\n## Heading 2\n### Heading 3\n\n**bold**, *italic*, `code`\n\n- a list item\n- [ ] a task\n- [x] a done task\n\n> a quote\n\n---\n\n[a link](https://koreader.rocks)\n\n```\ncode block\n```") end } }
        local files = {}
        for f in lfs.dir(dir) do if f:find("%.md$") then files[#files + 1] = f end end
        local onboard = "/mnt/onboard"
        if lfs.attributes(onboard, "mode") == "directory" then for f in lfs.dir(onboard) do if f:lower():find("%.md$") then files[#files + 1] = onboard .. "/" .. f end end end
        table.sort(files)
        for _, f in ipairs(files) do
            local path = f:find("^/") and f or (dir .. "/" .. f)
            items[#items + 1] = { text = f:match("[^/]+$"), callback = function()
                local fh = io.open(path); local t = fh and fh:read("*a") or ""; if fh then fh:close() end
                K.choose(f:match("[^/]+$"), { "Read", "Edit" }, function(a)
                    if a == 1 then show(f:match("[^/]+$"), t)
                    else K.input(f, "", function(nt) local o = io.open(path, "w"); if o then o:write(nt); o:close() end end, t, false, true) end
                end)
            end }
        end
        if m then K.refill(m, "Markdown", items) else m = K.menu{ title = "Markdown", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_markdown", is_doc_only = false }
