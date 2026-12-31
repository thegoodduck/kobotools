-- kobotools: Notes (plain .txt files in /mnt/onboard/Notes)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
-- first n bytes of s, never ending inside a UTF-8 character
local function ucut(s, n)
    if #s <= n then return s end
    while n > 0 and (s:byte(n + 1) or 0) >= 0x80 and (s:byte(n + 1) or 0) < 0xC0 do n = n - 1 end
    return s:sub(1, n)
end

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")
    local InputDialog = require("ui/widget/inputdialog")
    local ConfirmBox = require("ui/widget/confirmbox")
    local Device = require("device")
    local Font = require("ui/font")
    local FrameContainer = require("ui/widget/container/framecontainer")

    local function isDir(p) return lfs.attributes(p, "mode") == "directory" end
    local dir
    if isDir("/mnt/onboard") then
        dir = "/mnt/onboard/Notes"
        if not isDir(dir) then lfs.mkdir(dir) end
    else
        dir = KT.dataDir("notes")
    end

    local page, query = 1, nil
    local app

    local function readFile(p)
        local f = io.open(p, "rb")
        if not f then return "" end
        local s = f:read("*a") or ""
        f:close()
        return s
    end
    local function writeFile(p, s)
        local f, err = io.open(p, "wb")
        if not f then return false, err end
        f:write(s)
        f:close()
        return true
    end
    local function trim(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") end
    local function safeName(s)
        s = trim(s):gsub("[%c/\\:%*%?\"<>|]", " "):gsub("%s+", " ")
        if #s > 48 then
            s = s:sub(1, 48)
            -- do not cut in the middle of a UTF-8 sequence
            while #s > 0 and s:byte(-1) >= 0x80 and s:byte(-1) < 0xC0 do s = s:sub(1, -2) end
            if #s > 0 and s:byte(-1) >= 0xC0 then s = s:sub(1, -2) end
        end
        return trim(s)
    end
    local function uniquePath(base)
        local p = dir .. "/" .. base .. ".txt"
        local n = 2
        while lfs.attributes(p, "mode") do
            p = dir .. "/" .. base .. " (" .. n .. ").txt"
            n = n + 1
        end
        return p
    end

    local function listNotes()
        local out = {}
        local q = query and query:lower() or nil
        for f in lfs.dir(dir) do
            if f:lower():match("%.txt$") then
                local p = dir .. "/" .. f
                local at = lfs.attributes(p)
                if at and at.mode == "file" then
                    local body = readFile(p)
                    local name = f:gsub("%.[Tt][Xx][Tt]$", "")
                    if not q or name:lower():find(q, 1, true) or body:lower():find(q, 1, true) then
                        local snippet = ucut((body:gsub("%s+", " ")), 90)
                        out[#out + 1] = { path = p, name = name, mtime = at.modification or 0, snippet = snippet, size = at.size }
                    end
                end
            end
        end
        table.sort(out, function(a, b) return a.mtime > b.mtime end)
        return out
    end

    -- Full screen editor. note = nil for a new one.
    local function edit(note)
        local orig = note and readFile(note.path) or ""
        local d
        local function save(text, then_close)
            local path = note and note.path
            if not path then
                if trim(text) == "" then return true end
                local first = text:match("^%s*([^\n]*)") or ""
                local base = safeName(first)
                if base == "" then base = os.date("Note %Y-%m-%d %H%M") end
                path = uniquePath(base)
                note = { path = path }
            end
            local ok, err = writeFile(path, text)
            if not ok then UI.info("Could not save: " .. tostring(err)) return false end
            orig = text
            return true
        end
        d = InputDialog:new{
            title = note and note.name or "New note",
            input = orig,
            input_face = Font:getFace("cfont", 26),
            fullscreen = true,
            condensed = true,
            allow_newline = true,
            cursor_at_end = true,
            add_nav_bar = true,
            scroll_by_pan = true,
            keyboard_visible = note == nil,
            buttons = {{
                { text = "Cancel", id = "close", callback = function()
                    if d:getInputText() ~= orig then
                        UIManager:show(ConfirmBox:new{ text = "Discard changes?", ok_text = "Discard",
                            ok_callback = function() UIManager:close(d); app:rebuild() end })
                    else
                        UIManager:close(d); app:rebuild()
                    end
                end },
                { text = "Save", callback = function()
                    if save(d:getInputText()) then
                        UI.info("Saved", 1)
                    end
                end },
                { text = "Save & close", is_enter_default = false, callback = function()
                    if save(d:getInputText()) then
                        UIManager:close(d)
                        page = 1
                        app:rebuild()
                    end
                end },
            }},
        }
        UIManager:show(d)
        d:onShowKeyboard()
    end

    local function rename(note)
        UI.input{ title = "Rename note", text = note.name, ok = "Rename", cb = function(t)
            local base = safeName(t)
            if base == "" or base == note.name then return end
            local p = uniquePath(base)
            local ok, err = os.rename(note.path, p)
            if not ok then UI.info("Rename failed: " .. tostring(err)) return end
            app:rebuild()
        end }
    end

    local function noteSheet(note)
        UI.sheet(note.name, {
            { text = "Edit", cb = function() edit(note) end },
            { text = "Rename", cb = function() rename(note) end },
            { text = "Delete", cb = function()
                UI.confirm("Delete \"" .. note.name .. "\"?", "Delete", function()
                    os.remove(note.path)
                    app:rebuild()
                end)
            end },
        })
    end

    local function doSearch()
        UI.input{ title = "Search notes", text = query or "", hint = "Text in title or body", ok = "Search", cb = function(t)
            t = trim(t)
            query = t ~= "" and t or nil
            page = 1
            app:rebuild()
        end }
    end

    local function build(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local toolbar_h, foot_h, row_h, head_h = 100, 100, 140, 56
        local avail = bh - toolbar_h - foot_h - head_h - 90
        local per = math.max(1, math.floor(avail / row_h))
        local data = listNotes()
        local pages = math.max(1, math.ceil(#data / per))
        if page > pages then page = pages end

        local rows = {}
        for i = (page - 1) * per + 1, math.min(#data, page * per) do
            local n = data[i]
            local label = UI.vcol({
                UI.text(n.name, 30, { bold = true, max_width = inner - 150 }),
                UI.text(os.date("%Y-%m-%d %H:%M", n.mtime) .. "   " .. n.snippet, 19,
                    { fg = UI.GRAY, max_width = inner - 150 }),
            }, 4)
            table.insert(rows, UI.vcol({
                UI.hrow({
                    UI.tappable(label, inner - 140, row_h - 6, function() edit(n) end, function() noteSheet(n) end),
                    UI.btn{ text = "...", w = 110, h = 84, size = 30, cb = function() noteSheet(n) end },
                }, 0),
                UI.hline(inner),
            }, 0))
        end
        if #data == 0 then
            table.insert(rows, UI.vspace(60))
            table.insert(rows, UI.text(query and "No matching notes." or "No notes yet. Tap \"+ New\".", 32, { fg = UI.GRAY }))
        end

        local half = math.floor((inner - 12) / 2)
        local toolbar = UI.hrow({
            UI.btn{ text = "+ New", w = half, h = toolbar_h, size = 34, dark = true, cb = function() edit(nil) end },
            UI.btn{ text = query and "Clear search" or "Search", w = inner - half - 12, h = toolbar_h, size = 32,
                cb = function()
                    if query then query = nil; page = 1; app:rebuild() else doSearch() end
                end },
        }, 12)
        local head_text = (query and ("Search: \"" .. query .. "\"  -  ") or "") .. #data .. " note" .. (#data == 1 and "" or "s")
        local head = UI.text(head_text, 26, { fg = UI.GRAY, max_width = inner })
        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 14)
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), toolbar, UI.vspace(14), head, UI.vspace(10), area, UI.vspace(14), foot }, 0) }
    end

    app = UI.app{
        title = "Notes",
        on_exit = on_close,
        build = function(a, bw, bh) return build(bw, bh) end,
        on_swipe = function(dir_)
            if dir_ == "west" then page = page + 1; app:rebuild()
            elseif dir_ == "east" and page > 1 then page = page - 1; app:rebuild() end
        end,
    }
end
