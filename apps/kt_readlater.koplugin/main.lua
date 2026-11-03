-- kobotools: Read Later (fetch a web page, keep the readable text as clean HTML)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.readlater = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local X = dofile(plugin_dir .. "/extract.lua")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local InfoMessage = require("ui/widget/infomessage")

    local function isDir(p) return lfs.attributes(p, "mode") == "directory" end
    -- Articles live in the hidden app-data folder so Nickel doesn't import the .html files into
    -- the Kobo library. Articles saved by older versions in /mnt/onboard/ReadLater are moved over.
    local dir = KT.dataDir("readlater")
    local old = "/mnt/onboard/ReadLater"
    if isDir(old) then
        for f in lfs.dir(old) do
            if f ~= "." and f ~= ".." then os.rename(old .. "/" .. f, dir .. "/" .. f) end
        end
        lfs.rmdir(old)
    end

    local page = 1
    local app

    local function trim(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") end
    local function safeName(s)
        s = trim(s):gsub("[%c/\\:%*%?\"<>|]", " "):gsub("%s+", " ")
        if #s > 60 then
            s = s:sub(1, 60)
            while #s > 0 and s:byte(-1) >= 0x80 and s:byte(-1) < 0xC0 do s = s:sub(1, -2) end
            if #s > 0 and s:byte(-1) >= 0xC0 then s = s:sub(1, -2) end
        end
        s = trim(s)
        return s ~= "" and s or "Article"
    end
    local function uniquePath(base)
        local p = dir .. "/" .. base .. ".html"
        local n = 2
        while lfs.attributes(p, "mode") do
            p = dir .. "/" .. base .. " (" .. n .. ").html"
            n = n + 1
        end
        return p
    end

    -- ---------- fetching ----------
    local function fetch(url)
        local socket = require("socket")
        local socketutil = require("socketutil")
        local ltn12 = require("ltn12")
        local final_url = url
        for _ = 1, 8 do
            local http = final_url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(12, 45)
            local ok, r1, code, headers = pcall(function()
                local r, c, h = http.request{
                    url = final_url, method = "GET", redirect = false,
                    sink = socketutil.table_sink(sink),
                    headers = {
                        ["User-Agent"] = "Mozilla/5.0 (X11; Linux armv7l) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/100.0 Safari/537.36",
                        ["Accept"] = "text/html,application/xhtml+xml;q=0.9,*/*;q=0.5",
                        ["Accept-Encoding"] = "identity",
                    },
                }
                if r == nil then return nil, c or "no response", h end
                return r, c, h
            end)
            socketutil:reset_timeout()
            if not ok then return nil, "Request failed: " .. tostring(r1) end
            if not headers and type(code) ~= "number" then return nil, "Connection failed: " .. tostring(code) end
            local hdrs = headers or {}
            if type(code) == "number" and code >= 300 and code < 400 and hdrs.location then
                local loc = hdrs.location
                if loc:find("^//") then
                    loc = final_url:match("^(https?:)") .. loc
                elseif loc:find("^/") then
                    loc = final_url:match("^(https?://[^/]+)") .. loc
                elseif not loc:find("^https?://") then
                    loc = final_url:gsub("[^/]*$", "") .. loc
                end
                final_url = loc
            elseif code == 200 then
                return table.concat(sink), final_url, hdrs
            else
                return nil, "Server answered: " .. tostring(code)
            end
        end
        return nil, "Too many redirects"
    end

    local function addUrl(url)
        url = trim(url)
        if url == "" then return end
        if not url:find("^https?://") then url = "https://" .. url end
        local NetworkMgr = require("ui/network/manager")
        NetworkMgr:runWhenOnline(function()
            local msg = InfoMessage:new{ text = "Fetching...\n" .. url }
            UIManager:show(msg)
            UIManager:forceRePaint()
            UIManager:nextTick(function()
                local ok, body, final, hdrs = pcall(fetch, url)
                local err
                if not ok then err, body = tostring(body), nil
                elseif not body then err = final end
                local result
                if body then
                    local ct = ((hdrs and hdrs["content-type"]) or ""):lower()
                    if ct ~= "" and not ct:find("html") and not ct:find("xml") and not ct:find("text") then
                        err = "Not a web page (" .. ct .. ")"
                    else
                        local okx, res, e2 = pcall(function()
                            local cs = ct:match("charset=([%w%-_]+)")
                            local head = body:sub(1, 2048):lower()
                            cs = cs or head:match("charset=[\"']?([%w%-_]+)")
                            if cs and (cs:find("8859%-1") or cs:find("1252") or cs == "latin1") then
                                body = X.latin1ToUtf8(body)
                            end
                            return X.extract(body, final)
                        end)
                        if not okx then err = "Parse error: " .. tostring(res)
                        elseif not res then err = e2
                        else result = res end
                    end
                end
                UIManager:close(msg)
                if result then
                    local path = uniquePath(safeName(result.title))
                    local f, werr = io.open(path, "wb")
                    if not f then
                        UI.info("Could not save: " .. tostring(werr))
                    else
                        f:write(result.html)
                        f:close()
                        page = 1
                        UI.info("Saved:\n" .. result.title, 3)
                    end
                else
                    UI.info("Could not save page:\n" .. tostring(err), 6)
                end
                app:rebuild()
            end)
        end)
    end

    -- ---------- list ----------
    local function listArticles()
        local out = {}
        for f in lfs.dir(dir) do
            if f:lower():match("%.html?$") then
                local p = dir .. "/" .. f
                local at = lfs.attributes(p)
                if at and at.mode == "file" then
                    local fh = io.open(p, "rb")
                    local head = fh and fh:read(2500) or ""
                    if fh then fh:close() end
                    local src = head:match('name="source" content="([^"]*)"')
                    local host = src and src:match("^https?://([^/]+)") or ""
                    out[#out + 1] = { path = p, name = f:gsub("%.html?$", ""), mtime = at.modification or 0,
                        size = at.size or 0, host = host, src = src }
                end
            end
        end
        table.sort(out, function(a, b) return a.mtime > b.mtime end)
        return out
    end

    local function openArticle(a)
        local ReaderUI = require("apps/reader/readerui")
        -- when the reader closes KOReader shows its file manager: the plugin init below brings us back
        _G.KT_RL_RETURN = { on_close = on_close }
        local ok, err = pcall(function() ReaderUI:showReader(a.path) end)
        if not ok then UI.info("Cannot open: " .. tostring(err)) end
    end

    local function articleSheet(a)
        UI.sheet(a.name, {
            { text = "Open", cb = function() openArticle(a) end },
            { text = "Delete", cb = function()
                UI.confirm("Delete \"" .. a.name .. "\"?", "Delete", function()
                    os.remove(a.path)
                    app:rebuild()
                end)
            end },
        })
    end

    local function askUrl()
        local clip = ""
        pcall(function()
            local Device = require("device")
            if Device.input and Device.input.hasClipboardText and Device.input.hasClipboardText() then
                clip = Device.input.getClipboardText() or ""
            end
        end)
        UI.input{ title = "Add article URL", text = clip:find("^https?://") and clip or "https://",
            hint = "https://example.com/article", ok = "Fetch", cb = addUrl }
    end

    local function build(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local toolbar_h, foot_h, row_h, head_h = 100, 100, 140, 56
        local avail = bh - toolbar_h - foot_h - head_h - 90
        local per = math.max(1, math.floor(avail / row_h))
        local data = listArticles()
        local pages = math.max(1, math.ceil(#data / per))
        if page > pages then page = pages end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#data, page * per) do
            local a = data[i]
            local info = os.date("%Y-%m-%d", a.mtime) .. "   " .. math.max(1, math.floor(a.size / 1024)) .. " KB"
            if a.host ~= "" then info = a.host .. "   " .. info end
            local label = UI.vcol({
                UI.text(a.name, 30, { bold = true, max_width = inner - 150 }),
                UI.text(info, 19, { fg = UI.GRAY, max_width = inner - 150 }),
            }, 4)
            table.insert(rows, UI.vcol({
                UI.hrow({
                    UI.tappable(label, inner - 140, row_h - 6, function() openArticle(a) end, function() articleSheet(a) end),
                    UI.btn{ text = "...", w = 110, h = 76, size = 30, cb = function() articleSheet(a) end },
                }, 0),
                UI.hline(inner),
            }, 0))
        end
        if #data == 0 then
            table.insert(rows, UI.vspace(60))
            table.insert(rows, UI.text("No saved articles. Tap \"+ Add URL\".", 30, { fg = UI.GRAY }))
        end
        local toolbar = UI.btn{ text = "+ Add URL", w = inner, h = toolbar_h, size = 34, dark = true, cb = askUrl }
        local head = UI.text(#data .. " article" .. (#data == 1 and "" or "s") .. "   (tap to read)", 26,
            { fg = UI.GRAY, max_width = inner })
        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 14)
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), toolbar, UI.vspace(14), head, UI.vspace(10), area, UI.vspace(14), foot }, 0) }
    end

    app = UI.app{
        title = "Read Later",
        on_exit = on_close,
        build = function(a, bw, bh) return build(bw, bh) end,
        on_swipe = function(d)
            if d == "west" then page = page + 1; app:rebuild()
            elseif d == "east" and page > 1 then page = page - 1; app:rebuild() end
        end,
    }
end

local RL = WidgetContainer:extend{ name = "kt_readlater", is_doc_only = false }

-- Re-open the app after an article was read and the reader closed back to the file manager.
function RL:init()
    local ret = rawget(_G, "KT_RL_RETURN")
    if ret and self.ui and (self.ui.name == "filemanager" or self.ui.name == "FileManager") and not self.ui.document then
        _G.KT_RL_RETURN = nil
        local UIManager = require("ui/uimanager")
        UIManager:nextTick(function()
            local open_fn = _G.KT_APPS and _G.KT_APPS.readlater
            if open_fn then open_fn(ret.on_close) end
        end)
    end
end

return RL
