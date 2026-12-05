-- (shared helper block, duplicated per app on purpose: each plugin is self-contained)
local Device = require("device")
local Screen = Device.screen
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local InfoMessage = require("ui/widget/infomessage")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")

local H = {}

local function kt()
    return package.loaded["kt_common"]
end

-- Persistent LuaSettings for this app (falls back to a temp dir if kt_common is missing).
function H.settings(app)
    local dir
    local K = kt()
    if K and K.dataDir then
        local ok, d = pcall(K.dataDir, app)
        if ok then dir = d end
    end
    dir = dir or ("/tmp/kobotools-" .. app)
    if not dir:find("^/mnt") then pcall(function() require("libs/libkoreader-lfs").mkdir(dir) end) end
    return require("luasettings"):open(dir .. "/settings.lua")
end

function H.info(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout or 4 })
end

-- Full-screen list. o = { title, items, on_close, left_icon, on_left, per_page, font_size }
-- Items: { text=, mandatory=, callback=, bold=, dim=, hold_callback= }
-- Only the root menu gets on_close (quits the app); sub-menus just close.
function H.menu(o)
    local m = (o.max_lines and require("ktkit").tallMenu() or Menu):new{
        title = o.title,
        item_table = o.items or {},
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        is_borderless = true,
        is_popout = false,
        is_enable_shortcut = false,
        items_per_page = o.per_page or 9,
        items_font_size = o.font_size,
        items_mandatory_font_size = o.mandatory_font_size,
        title_bar_left_icon = o.left_icon,
        close_callback = o.on_close,
        multilines_show_more_text = o.multiline,
        items_max_lines = o.max_lines,
        single_line = o.single_line,
    }
    m.onMenuSelect = function(_self, item)
        if item.callback then
            local ok, err = pcall(item.callback)
            if not ok then
                logger.err("kobotools menu callback:", err)
                H.info("Error: " .. tostring(err))
            end
        end
        return true
    end
    m.onMenuHold = function(_self, item)
        if item.hold_callback then pcall(item.hold_callback) end
        return true
    end
    if o.on_left then m.onLeftButtonTap = o.on_left end
    UIManager:show(m)
    return m
end

function H.close(w)
    if w then UIManager:close(w) end
end

-- Replace menu content in place.
function H.refill(m, title, items)
    m:switchItemTable(title, items)
end

function H.viewer(title, text, opts)
    opts = opts or {}
    local TextViewer = require("ui/widget/textviewer")
    local size = opts.font_size or 26
    local v = TextViewer:new{
        title = title,
        text = text,
        width = opts.width or Screen:getWidth(),
        height = opts.height or Screen:getHeight(),
        text_type = "general",
        text_types = { general = { monospace_font = opts.mono or false, font_size = size, justified = false } },
        buttons_table = opts.buttons,
        add_default_buttons = opts.buttons and true or nil,
        auto_para_direction = true,
    }
    UIManager:show(v)
    return v
end

function H.input(title, hint, cb, initial, numeric)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = title,
        input = initial or "",
        input_hint = hint,
        input_type = numeric and "number" or nil,
        buttons = {{
            { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "OK", is_enter_default = true, callback = function()
                local t = dlg:getInputText()
                UIManager:close(dlg)
                cb(t)
            end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function H.confirm(text, ok_cb, ok_text)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{ text = text, ok_text = ok_text or "OK", ok_callback = ok_cb })
end

-- Run fn(); when online. Shows "text" while working. done(a, b) gets fn's results.
function H.work(text, fn, done)
    local function go()
        local msg = InfoMessage:new{ text = text }
        UIManager:show(msg)
        UIManager:forceRePaint()
        local ok, a, b = pcall(fn)
        UIManager:close(msg)
        UIManager:forceRePaint()
        if not ok then
            logger.err("kobotools work:", a)
            H.info("Error: " .. tostring(a), 5)
            return
        end
        if done then
            local ok2, err = pcall(done, a, b)
            if not ok2 then
                logger.err("kobotools done:", err)
                H.info("Error: " .. tostring(err), 5)
            end
        end
    end
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.runWhenOnline then
        NetworkMgr:runWhenOnline(go)
    else
        go()
    end
end

-- Blocking HTTP GET (follows redirects). Returns body or nil, errmsg. Never throws.
function H.fetch(url, headers, t_block, t_total)
    local ok, body, err = pcall(function()
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local hdrs = headers or { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" }
        for _hop = 1, 6 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(t_block or 12, t_total or 40)
            local r, code, rh = http.request{
                url = url,
                method = "GET",
                headers = hdrs,
                sink = socketutil.table_sink(sink),
            }
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(code) end
            if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and rh and rh.location then
                local loc = rh.location
                if loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc end
                url = loc
            else
                if code ~= 200 then return nil, "HTTP " .. tostring(code) end
                return table.concat(sink)
            end
        end
        return nil, "too many redirects"
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(body)
    end
    return body, err
end

-- GET + JSON decode. Returns table or nil, errmsg.
function H.getJSON(url, t_block, t_total)
    local body, err = H.fetch(url, nil, t_block, t_total)
    if not body then return nil, err end
    local ok, data = pcall(function() return require("json").decode(body) end)
    if not ok or type(data) ~= "table" then return nil, "bad response" end
    return data
end

function H.urlencode(s)
    return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", hellip = "...",
    mdash = "-", ndash = "-", lsquo = "'", rsquo = "'", ldquo = '"', rdquo = '"', copy = "(c)",
    laquo = "<<", raquo = ">>", bull = "*", middot = "-", euro = "EUR", trade = "TM", reg = "(R)" }

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64) end
    return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
        0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end

function H.decodeEntities(s)
    s = s:gsub("&#[xX](%x+);", function(h) local n = tonumber(h, 16); return n and utf8char(n) or "" end)
    s = s:gsub("&#(%d+);", function(d) local n = tonumber(d); return n and utf8char(n) or "" end)
    s = s:gsub("&(%a+);", function(name) return ENT[name] or ENT[name:lower()] or ("&" .. name .. ";") end)
    return s
end

-- Tolerant HTML -> plain text.
function H.html2text(s)
    if not s or s == "" then return "" end
    s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    s = s:gsub("<!%-%-.-%-%->", "")
    s = s:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
    s = s:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
    s = s:gsub("</[pP]>", "\n\n")
    s = s:gsub("<[pP][%s>/][^>]*>", "\n\n")
    s = s:gsub("<[pP]>", "\n\n")
    s = s:gsub("</[dD][iI][vV]>", "\n")
    s = s:gsub("</[hH]%d>", "\n\n")
    s = s:gsub("<[hH]%d[^>]*>", "\n\n")
    s = s:gsub("<[lL][iI][^>]*>", "\n * ")
    s = s:gsub("<[pP][rR][eE][^>]*>", "\n")
    s = s:gsub("</[pP][rR][eE]>", "\n")
    s = s:gsub("<[aA]%s[^>]-[hH][rR][eE][fF]%s*=%s*[\"']([^\"']*)[\"'][^>]*>(.-)</[aA]>", function(href, txt)
        local plain = txt:gsub("<[^>]*>", "")
        if plain == "" or plain == href or not href:find("^https?://") then return plain end
        return plain .. " [" .. href .. "]"
    end)
    s = s:gsub("<[^>]*>", "")
    s = H.decodeEntities(s)
    s = s:gsub("\r", "")
    s = s:gsub("[ \t]+\n", "\n")
    s = s:gsub("\n[ \t]+", "\n")
    s = s:gsub("\n\n\n+", "\n\n")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- Word-wrap (byte based, good enough) with a per-line prefix.
function H.wrap(text, width, prefix)
    prefix = prefix or ""
    local out = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            if #line + #word + 1 > width and line ~= "" then
                out[#out + 1] = prefix .. line
                line = word
            else
                line = (line == "") and word or (line .. " " .. word)
            end
        end
        out[#out + 1] = prefix .. line
    end
    return table.concat(out, "\n")
end

function H.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end


function H.fmtSize(n)
    n = tonumber(n) or 0
    if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
    if n >= 1024 then return string.format("%d KB", math.floor(n / 1024)) end
    return n .. " B"
end

local function absUrl(base, loc)
    if loc:find("^https?://") then return loc end
    if loc:find("^//") then return base:match("^(https?:)") .. loc end
    if loc:find("^/") then return base:match("^(https?://[^/]+)") .. loc end
    return (base:match("^(.*/)") or base) .. loc
end

-- Resolve redirects with HEAD. Returns final_url, content_length(or nil). Never throws.
function H.resolve(url)
    local ok, u, len = pcall(function()
        local hdrs = { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" }
        for _hop = 1, 6 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            require("socketutil"):set_timeout(12, 30)
            local r, code, rh = http.request{ url = url, method = "HEAD", headers = hdrs, redirect = false }
            require("socketutil"):reset_timeout()
            if r == nil then return url, nil end
            if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and rh and rh.location then
                url = absUrl(url, rh.location)
            elseif code == 200 then
                return url, tonumber(rh and rh["content-length"])
            else
                return url, nil
            end
        end
        return url, nil
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return url, nil
    end
    return u, len
end

-- Blocking download of url to path (via path..".part"). on_progress(bytes, total) is called ~1/s.
-- Returns true or nil, errmsg. Never throws.
function H.download(url, path, on_progress, total)
    local part = path .. ".part"
    local fh
    local ok, res, err = pcall(function()
        local socketutil = require("socketutil")
        local final, len = H.resolve(url)
        total = total or len
        fh = io.open(part, "wb")
        if not fh then return nil, "cannot write " .. part end
        local got, last = 0, os.time()
        local function sink(chunk)
            if chunk and #chunk > 0 then
                fh:write(chunk)
                got = got + #chunk
                local now = os.time()
                if on_progress and now - last >= 1 then
                    last = now
                    pcall(on_progress, got, total)
                end
            end
            return 1
        end
        local http = final:find("^https") and require("ssl.https") or require("socket.http")
        socketutil:set_timeout(20, 600)
        local r, code = http.request{
            url = final, method = "GET",
            headers = { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" },
            sink = sink,
        }
        socketutil:reset_timeout()
        fh:close(); fh = nil
        if r == nil then return nil, "network error: " .. tostring(code) end
        if code ~= 200 then return nil, "HTTP " .. tostring(code) end
        if got == 0 then return nil, "empty response" end
        os.remove(path)
        if not os.rename(part, path) then return nil, "cannot save file" end
        return true
    end)
    if fh then pcall(fh.close, fh) end
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        os.remove(part)
        return nil, tostring(res)
    end
    if not res then os.remove(part) end
    return res, err
end

-- Modal progress box. local p = H.progress("Title"); p.update(text, fraction_or_nil); p.close()
function H.progress(title)
    local CenterContainer = require("ui/widget/container/centercontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local ProgressWidget = require("ui/widget/progresswidget")
    local Font = require("ui/font")
    local Blitbuffer = require("ffi/blitbuffer")
    local Geom = require("ui/geometry")
    local dlg
    local P = {}
    local W = math.min(Screen:getWidth() - 100, 800)
    function P.update(text, frac)
        if dlg then UIManager:close(dlg) end
        local g = VerticalGroup:new{ align = "left" }
        table.insert(g, TextBoxWidget:new{ text = title, face = Font:getFace("cfont", 28), width = W, bold = true })
        table.insert(g, VerticalSpan:new{ width = 16 })
        if frac then
            table.insert(g, ProgressWidget:new{ width = W, height = 36, percentage = math.max(0, math.min(1, frac)),
                margin_h = 0, margin_v = 0 })
            table.insert(g, VerticalSpan:new{ width = 12 })
        end
        table.insert(g, TextBoxWidget:new{ text = text, face = Font:getFace("cfont", 26), width = W })
        dlg = CenterContainer:new{
            dimen = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() },
            FrameContainer:new{ background = Blitbuffer.COLOR_WHITE, bordersize = 3, radius = 8, padding = 24, g },
        }
        UIManager:show(dlg)
        UIManager:forceRePaint()
    end
    function P.close()
        if dlg then UIManager:close(dlg); dlg = nil; UIManager:forceRePaint() end
    end
    return P
end

function H.register(name, fn)
    _G.KT_APPS = rawget(_G, "KT_APPS") or {}
    _G.KT_APPS[name] = fn
end
-- (end shared helper block)

local lfs = require("libs/libkoreader-lfs")

local API = "https://gutendex.com/books/"

local TOPICS = {
    "Fiction", "Science fiction", "Mystery", "Adventure", "Romance", "Horror", "Fantasy", "Humor",
    "Children", "Poetry", "Drama", "Philosophy", "History", "Biography", "Science", "Travel",
    "Religion", "Art", "Music", "Cooking", "Economics", "War",
}

local LANGS = {
    { "", "Any language" }, { "en", "English" }, { "fr", "Francais" }, { "de", "Deutsch" },
    { "es", "Espanol" }, { "it", "Italiano" }, { "pt", "Portugues" }, { "nl", "Nederlands" },
    { "fi", "Suomi" }, { "sv", "Svenska" }, { "ru", "Russian" }, { "la", "Latin" },
    { "el", "Greek" }, { "zh", "Chinese" }, { "eo", "Esperanto" }, { "pl", "Polski" },
}

local function booksDir()
    local base
    if lfs.attributes("/mnt/onboard", "mode") == "directory" then
        base = "/mnt/onboard/Books/Gutenberg"
        for _, d in ipairs({ "/mnt/onboard/Books", base }) do
            if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
        end
        if lfs.attributes(base, "mode") == "directory" then return base end
    end
    local K = package.loaded["kt_common"]
    return K.dataDir("gutenberg")
end

-- "Dickens, Charles" -> "Charles Dickens"
local function niceName(n)
    n = tostring(n or "")
    local last, first = n:match("^(.-),%s*(.+)$")
    if last then return first .. " " .. last end
    return n
end

local function authorsOf(b, max)
    local out = {}
    for _i, a in ipairs(b.authors or {}) do out[#out + 1] = niceName(a.name) end
    if #out == 0 then return "Unknown author" end
    if max and #out > max then
        local first = out[1]
        return first .. " et al."
    end
    return table.concat(out, "; ")
end

local function utf8trunc(s, maxbytes)
    if #s <= maxbytes then return s end
    local cut = maxbytes
    while cut > 0 do
        local c = s:byte(cut + 1)
        if c and c >= 0x80 and c < 0xC0 then cut = cut - 1 else break end
    end
    return s:sub(1, cut)
end

local function safeName(s)
    s = s:gsub("[%c/\\:%*%?\"<>|]", " "):gsub("%s+", " ")
    return H.trim(s)
end

local function fileNameFor(b)
    local a = safeName(authorsOf(b, 1))
    local t = safeName((b.title or "Book " .. tostring(b.id)):gsub("\r?\n", " "))
    a = utf8trunc(a, 60)
    t = utf8trunc(t, 120)
    t = t:gsub("[%s%.]+$", "")
    return H.trim(a) .. " - " .. H.trim(t) .. ".epub"
end

local function dlCount(n)
    n = tonumber(n) or 0
    if n >= 1000 then return string.format("%.1fk", n / 1000) end
    return tostring(n)
end

local function bookYears(a)
    if a.birth_year or a.death_year then
        return " (" .. tostring(a.birth_year or "?") .. "-" .. tostring(a.death_year or "") .. ")"
    end
    return ""
end

local function epubCandidates(b, images)
    local f = b.formats or {}
    local url = f["application/epub+zip"]
    if not url then
        for k, v in pairs(f) do
            if tostring(k):find("^application/epub") then url = v end
        end
    end
    local base = "https://www.gutenberg.org/ebooks/" .. tostring(b.id)
    local list, seen = {}, {}
    local function add(u)
        if u and not seen[u] then seen[u] = true; list[#list + 1] = u end
    end
    -- prefer the "images" variant (unless turned off); fall back to the no-images one
    if images ~= false then
        if url and not url:find("noimages") then add(url) end
        add(base .. ".epub3.images")
        add(base .. ".epub.images")
    end
    add(base .. ".epub.noimages")
    if url then add(url) end
    return list, url ~= nil
end

local function isZip(path)
    local fh = io.open(path, "rb")
    if not fh then return false end
    local head = fh:read(2)
    fh:close()
    return head == "PK"
end

local function queryUrl(p)
    local q = {}
    if p.search and p.search ~= "" then q[#q + 1] = "search=" .. H.urlencode(p.search) end
    if p.topic and p.topic ~= "" then q[#q + 1] = "topic=" .. H.urlencode(p.topic) end
    if p.lang and p.lang ~= "" then q[#q + 1] = "languages=" .. p.lang end
    return API .. ((#q > 0) and ("?" .. table.concat(q, "&")) or "")
end

H.register("gutenberg", function(on_close)
    local S = H.settings("gutenberg")
    local lang = S:readSetting("lang") or "en"
    local images = S:readSetting("images") ~= false
    local main
    local buildMain

    local function save()
        S:saveSetting("lang", lang)
        S:saveSetting("images", images)
        S:flush()
    end

    local function langLabel()
        for _i, l in ipairs(LANGS) do if l[1] == lang then return l[2] end end
        return lang
    end

    -- Open a downloaded book in KOReader's reader.
    local function openBook(path)
        _G.KT_GUTENBERG_RETURN = on_close
        local ok, err = pcall(function()
            local ReaderUI = require("apps/reader/readerui")
            ReaderUI:showReader(path)
        end)
        if not ok then
            _G.KT_GUTENBERG_RETURN = nil
            H.info("Could not open the book:\n" .. tostring(err), 6)
        end
    end

    local function offerOpen(path, size)
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{
            text = "Saved " .. H.fmtSize(size) .. " to:\n" .. path ..
                "\n\nNickel will import it into your library after you leave KOReader (Exit the app).",
            ok_text = "Open now",
            cancel_text = "Later",
            ok_callback = function() openBook(path) end,
        })
    end

    local function download(book)
        local dir = booksDir()
        local path = dir .. "/" .. fileNameFor(book)
        local cands, has_api = epubCandidates(book, images)
        if not has_api then
            H.info("This book has no EPUB edition on Project Gutenberg.", 5)
            return
        end
        local function go()
            local P = H.progress("Downloading\n" .. (book.title or ""))
            P.update("Connecting...", nil)
            local okdl, lasterr = false, nil
            for i, u in ipairs(cands) do
                local label = (u:find("noimages") and "(no images) " or "")
                local res, err = H.download(u, path, function(got, total)
                    if total and total > 0 then
                        P.update(label .. H.fmtSize(got) .. " of " .. H.fmtSize(total) ..
                            string.format("  (%d%%)", math.floor(got * 100 / total)), got / total)
                    else
                        P.update(label .. H.fmtSize(got) .. " downloaded", nil)
                    end
                end)
                if res and isZip(path) then
                    okdl = true
                    break
                end
                if res then os.remove(path); err = "not an EPUB file" end
                lasterr = err
                if i < #cands then P.update("Trying another edition...", nil) end
            end
            P.close()
            if not okdl then
                H.info("Download failed:\n" .. tostring(lasterr), 6)
                return
            end
            local size = lfs.attributes(path, "size") or 0
            offerOpen(path, size)
        end
        local ok, NetworkMgr = pcall(require, "ui/network/manager")
        local function safe_go()
            local ok2, err = pcall(go)
            if not ok2 then
                require("logger").err("gutenberg download:", err)
                H.info("Error: " .. tostring(err), 6)
            end
        end
        if ok and NetworkMgr and NetworkMgr.runWhenOnline then
            NetworkMgr:runWhenOnline(safe_go)
        else
            safe_go()
        end
    end

    local function showBook(b)
        local lines = {}
        lines[#lines + 1] = b.title or "(untitled)"
        lines[#lines + 1] = string.rep("=", 30)
        local au = {}
        for _i, a in ipairs(b.authors or {}) do au[#au + 1] = niceName(a.name) .. bookYears(a) end
        lines[#lines + 1] = "Author: " .. ((#au > 0) and table.concat(au, "; ") or "Unknown")
        if b.translators and #b.translators > 0 then
            local t = {}
            for _i, a in ipairs(b.translators) do t[#t + 1] = niceName(a.name) end
            lines[#lines + 1] = "Translator: " .. table.concat(t, "; ")
        end
        lines[#lines + 1] = "Language: " .. table.concat(b.languages or {}, ", ")
        lines[#lines + 1] = "Downloads: " .. tostring(b.download_count or 0)
        lines[#lines + 1] = "Gutenberg ID: " .. tostring(b.id)
        local _, has = epubCandidates(b)
        lines[#lines + 1] = "EPUB: " .. (has and "available" or "not available")
        local summary = b.summaries and b.summaries[1]
        if summary and summary ~= "" then
            lines[#lines + 1] = ""
            lines[#lines + 1] = H.trim((summary:gsub("%s*%(This is an automatically generated summary%.%)", "")))
        end
        if b.subjects and #b.subjects > 0 then
            lines[#lines + 1] = ""
            lines[#lines + 1] = "Subjects:"
            for i, s in ipairs(b.subjects) do
                if i > 12 then break end
                lines[#lines + 1] = " * " .. s
            end
        end
        if b.bookshelves and #b.bookshelves > 0 then
            lines[#lines + 1] = ""
            lines[#lines + 1] = "Bookshelves:"
            for i, s in ipairs(b.bookshelves) do
                if i > 8 then break end
                lines[#lines + 1] = " * " .. s
            end
        end
        local path = booksDir() .. "/" .. fileNameFor(b)
        local exists = lfs.attributes(path, "mode") == "file"
        local viewer
        local row = {
            { text = exists and "Download again" or "Download EPUB", callback = function() download(b) end },
        }
        if exists then
            table.insert(row, 1, { text = "Open", callback = function() openBook(path) end })
        end
        viewer = H.viewer(b.title or "Book", table.concat(lines, "\n"), { font_size = 26, buttons = { row } })
    end

    -- Show a list of books fetched from `url`. title is the menu title.
    local function showBooks(title, url)
        H.work("Contacting Project Gutenberg...\n(the server can be slow)", function() return H.getJSON(url, 30, 100) end, function(data, err)
            if not data then
                H.info("Could not load the book list:\n" .. tostring(err), 6)
                return
            end
            local results = data.results or {}
            if #results == 0 then
                H.info("No books found.")
                return
            end
            local m
            local items = {}
            local function addBooks(res)
                for _i, b in ipairs(res) do
                    items[#items + 1] = {
                        text = ((b.title or "(untitled)"):gsub("\r?\n", " ")) .. " - " .. authorsOf(b, 2),
                        mandatory = dlCount(b.download_count),
                        callback = function() showBook(b) end,
                    }
                end
            end
            local next_url = data.next
            local more_idx
            local function addMore()
                more_idx = nil
                if next_url and next_url ~= "" then
                    items[#items + 1] = { text = "Load more results...", bold = true, callback = function()
                        local u = next_url
                        H.work("Loading more...", function() return H.getJSON(u, 30, 100) end, function(d2, e2)
                            if not d2 then H.info("Could not load more:\n" .. tostring(e2), 6); return end
                            items[#items] = nil -- remove the "more" row
                            local first_new = #items + 1
                            addBooks(d2.results or {})
                            next_url = d2.next
                            addMore()
                            m:switchItemTable(title, items, first_new)
                        end)
                    end }
                end
            end
            addBooks(results)
            addMore()
            local count = tonumber(data.count)
            local ttl = title .. (count and (" (" .. count .. ")") or "")
            m = H.menu{ title = ttl, items = items, per_page = 7, font_size = 26, mandatory_font_size = 22 }
        end)
    end

    local function doSearch(q)
        q = H.trim(q)
        if q == "" then return end
        showBooks("Search: " .. q, queryUrl{ search = q, lang = lang })
    end

    local function chooseTopic()
        local items = {}
        local m
        for _i, t in ipairs(TOPICS) do
            items[#items + 1] = { text = t, callback = function()
                UIManager:close(m)
                showBooks(t, queryUrl{ topic = t:lower(), lang = lang })
            end }
        end
        items[#items + 1] = { text = "Back", callback = function() UIManager:close(m) end }
        m = H.menu{ title = "Topics (" .. langLabel() .. ")", items = items, per_page = 8, font_size = 28 }
    end

    local function chooseLang()
        local items = {}
        local m
        for _i, l in ipairs(LANGS) do
            items[#items + 1] = { text = l[2], mandatory = (l[1] ~= "") and l[1] or "", bold = (l[1] == lang),
                callback = function()
                    lang = l[1]
                    save()
                    UIManager:close(m)
                    H.refill(main, "Project Gutenberg", buildMain())
                end }
        end
        items[#items + 1] = { text = "Back", callback = function() UIManager:close(m) end }
        m = H.menu{ title = "Language filter", items = items, per_page = 8, font_size = 28 }
    end

    local function listDownloads()
        local dir = booksDir()
        local files = {}
        local ok = pcall(function()
            for f in lfs.dir(dir) do
                if f:lower():match("%.epub$") then
                    local at = lfs.attributes(dir .. "/" .. f)
                    if at and at.mode == "file" then
                        files[#files + 1] = { name = f, size = at.size or 0, mtime = at.modification or 0 }
                    end
                end
            end
        end)
        if not ok or #files == 0 then
            H.info("No downloaded books yet.\n\n" .. dir)
            return
        end
        table.sort(files, function(a, b) return a.mtime > b.mtime end)
        local m
        local items = {}
        local function rebuild()
            items = {}
            for _i, f in ipairs(files) do
                items[#items + 1] = {
                    text = (f.name:gsub("%.epub$", "")),
                    mandatory = H.fmtSize(f.size),
                    callback = function() openBook(dir .. "/" .. f.name) end,
                    hold_callback = function()
                        H.confirm("Delete this book from the device?\n\n" .. f.name, function()
                            os.remove(dir .. "/" .. f.name)
                            for i, x in ipairs(files) do if x == f then table.remove(files, i) break end end
                            if #files == 0 then UIManager:close(m) else m:switchItemTable("Downloaded (hold to delete)", rebuild()) end
                        end, "Delete")
                    end,
                }
            end
            return items
        end
        m = H.menu{ title = "Downloaded (hold to delete)", items = rebuild(), per_page = 7, font_size = 26,
            mandatory_font_size = 22 }
    end

    buildMain = function()
        return {
            { text = "Search books...", bold = true, callback = function()
                H.input("Search Project Gutenberg", "title or author", doSearch)
            end },
            { text = "Popular books", bold = true, callback = function()
                showBooks("Popular", queryUrl{ lang = lang })
            end },
            { text = "Browse by topic", callback = chooseTopic },
            { text = "Language filter", mandatory = langLabel(), callback = chooseLang },
            { text = "EPUB images", mandatory = images and "with images" or "text only", callback = function()
                images = not images
                save()
                H.refill(main, "Project Gutenberg", buildMain())
            end },
            { text = "Downloaded books", callback = listDownloads },
            { text = "Exit", bold = true, callback = on_close },
        }
    end

    main = H.menu{ title = "Project Gutenberg", items = buildMain(), on_close = on_close, per_page = 8, font_size = 30 }
end)

-- After the reader (opened via "Open now") closes, KOReader shows its file manager;
-- bring the Gutenberg menu back on top of it.
local G = WidgetContainer:extend{ name = "kt_gutenberg", is_doc_only = false }
function G:init()
    local back = rawget(_G, "KT_GUTENBERG_RETURN")
    if back and self.ui and not self.ui.document then
        _G.KT_GUTENBERG_RETURN = nil
        UIManager:nextTick(function()
            local fn = _G.KT_APPS and _G.KT_APPS.gutenberg
            if fn then pcall(fn, back) end
        end)
    end
end
return G
