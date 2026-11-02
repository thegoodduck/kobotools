-- Typewriter: Distraction-free writing: documents saved as .txt with word counts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.typewriter = function(on_close)
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local dir = K.dataDir("typewriter")
    local m
    local build
    local function wc(t) local n = 0 for _ in t:gmatch("%S+") do n = n + 1 end return n end
    local function readf(p) local f = io.open(p, "rb"); if not f then return "" end local d = f:read("*a"); f:close(); return d end
    local function writef(p, t) local f = io.open(p, "wb"); if f then f:write(t); f:close() end end
    local function edit(name)
        local path = dir .. "/" .. name
        local InputDialog = require("ui/widget/inputdialog")
        local UIManager = require("ui/uimanager")
        local dlg
        dlg = InputDialog:new{
            title = name:gsub("%.txt$", ""), input = readf(path), fullscreen = true, allow_newline = true, condensed = true,
            add_nav_bar = true, scroll_by_pan = true,
            save_callback = function(content) writef(path, content); return true, "Saved (" .. wc(content) .. " words)" end,
            buttons = {{
                { text = "Close", id = "close", callback = function() UIManager:close(dlg); build() end },
                { text = "Words", callback = function() local t = dlg:getInputText(); K.info(wc(t) .. " words, " .. #t .. " characters", 2) end },
                { text = "Save", callback = function() local t = dlg:getInputText(); writef(path, t); K.info("Saved — " .. wc(t) .. " words", 2) end },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end
    build = function()
        local docs = {}
        for f in lfs.dir(dir) do if f:find("%.txt$") then local a = lfs.attributes(dir .. "/" .. f); docs[#docs + 1] = { f, a and a.modification or 0 } end end
        table.sort(docs, function(a, b) return a[2] > b[2] end)
        local items = { { text = "＋ New document", callback = function() K.input("Document name", "", function(t)
            t = t:gsub("[/\\:]", "-"); if t == "" then return end
            if not t:find("%.txt$") then t = t .. ".txt" end
            if lfs.attributes(dir .. "/" .. t) == nil then writef(dir .. "/" .. t, "") end
            edit(t) end) end } }
        for _, d in ipairs(docs) do
            items[#items + 1] = { text = d[1]:gsub("%.txt$", ""), mandatory = wc(readf(dir .. "/" .. d[1])) .. " words · " .. os.date("%d %b", d[2]), callback = function() edit(d[1]) end,
                hold_callback = function() K.confirm("Delete " .. d[1] .. "?", function() os.remove(dir .. "/" .. d[1]); build() end, "Delete") end }
        end
        items[#items + 1] = { text = "Files are in " .. dir }
        if m then K.refill(m, "Typewriter (hold = delete)", items) else m = K.menu{ title = "Typewriter (hold = delete)", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_typewriter", is_doc_only = false }
