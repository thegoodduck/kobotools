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
        width = Screen:getWidth(),
        height = Screen:getHeight(),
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
function H.fetch(url, headers)
    local ok, body, err = pcall(function()
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local hdrs = headers or { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" }
        for _hop = 1, 6 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(12, 40)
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
function H.getJSON(url)
    local body, err = H.fetch(url)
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

function H.register(name, fn)
    _G.KT_APPS = rawget(_G, "KT_APPS") or {}
    _G.KT_APPS[name] = fn
end
-- (end shared helper block)

local MAX_HISTORY = 20

local LANG_NAMES = {
    en = "English", fr = "Francais", ru = "Russkiy", de = "Deutsch", es = "Espanol", it = "Italiano",
    pt = "Portugues", nl = "Nederlands", pl = "Polski", uk = "Ukrainska", ja = "Nihongo", zh = "Zhongwen",
    simple = "Simple English", sv = "Svenska", cs = "Cestina",
}
local LANG_NATIVE = {
    fr = "Français", ru = "Русский", de = "Deutsch", es = "Español", it = "Italiano", pt = "Português",
    uk = "Українська", pl = "Polski", cs = "Čeština", sv = "Svenska", nl = "Nederlands",
}
local function langLabel(code)
    return code .. " - " .. (LANG_NATIVE[code] or LANG_NAMES[code] or code)
end

local function api(lang)
    return "https://" .. lang .. ".wikipedia.org/w/api.php"
end

local function search(lang, query)
    local url = api(lang) .. "?action=opensearch&format=json&limit=20&namespace=0&redirects=resolve&search=" ..
        H.urlencode(query)
    local data, err = H.getJSON(url)
    if not data then return nil, err end
    local titles, descs = data[2], data[3]
    if type(titles) ~= "table" then return nil, "unexpected response" end
    local out = {}
    for i, t in ipairs(titles) do
        local d = descs and descs[i]
        out[#out + 1] = { title = t, desc = (type(d) == "string") and d or "" }
    end
    return out
end

local function randomTitle(lang)
    local data, err = H.getJSON(api(lang) .. "?action=query&format=json&list=random&rnnamespace=0&rnlimit=1")
    if not data then return nil, err end
    local r = data.query and data.query.random and data.query.random[1]
    if not r then return nil, "unexpected response" end
    return r.title
end

-- returns { title=, text=, intro= } or nil, err
local function fetchArticle(lang, title)
    local url = api(lang) .. "?action=query&format=json&formatversion=2&prop=extracts&explaintext=1" ..
        "&redirects=1&titles=" .. H.urlencode(title)
    local data, err = H.getJSON(url)
    if not data then return nil, err end
    local page = data.query and data.query.pages and data.query.pages[1]
    if not page or page.missing then return nil, "Article not found." end
    local text = page.extract or ""
    if text == "" then return nil, "Article has no text content." end
    text = text:gsub("\r", "")
    -- tidy section headings: "\n\n\n== History ==\n" -> "\n\n== History ==\n"
    text = text:gsub("\n\n\n+(=+ .- =+)\n", "\n\n%1\n")
    text = text:gsub("\n\n\n+", "\n\n")
    local intro = text:match("^(.-)\n\n=+ .- =+\n") or text
    return { title = page.title or title, text = text, intro = intro }
end

H.register("wiki", function(on_close)
    local S = H.settings("wiki")
    local lang = S:readSetting("lang") or "en"
    local langs = S:readSetting("langs") or { "en", "fr", "ru" }
    local history = S:readSetting("history") or {}
    local main

    local function save()
        S:saveSetting("lang", lang)
        S:saveSetting("langs", langs)
        S:saveSetting("history", history)
        S:flush()
    end

    local function addHistory(l, title)
        for i = #history, 1, -1 do
            if history[i].lang == l and history[i].title == title then table.remove(history, i) end
        end
        table.insert(history, 1, { lang = l, title = title })
        while #history > MAX_HISTORY do table.remove(history) end
        save()
    end

    local buildMain

    local function openArticle(l, title)
        H.work("Loading \"" .. title .. "\"...", function() return fetchArticle(l, title) end, function(art, err)
            if not art then
                H.info("Could not load article:\n" .. tostring(err), 6)
                return
            end
            addHistory(l, art.title)
            if main then H.refill(main, "Wikipedia", buildMain()) end
            local viewer
            local intro_only = false
            local function show()
                if viewer then UIManager:close(viewer) end
                local body = intro_only and art.intro or art.text
                viewer = H.viewer(art.title .. " [" .. l .. "]", art.title .. "\n" .. string.rep("=", 30) .. "\n\n" .. body, {
                    font_size = 26,
                    buttons = {{
                        { text = intro_only and "Show full article" or "Intro only", callback = function()
                            intro_only = not intro_only
                            show()
                        end },
                    }},
                })
            end
            show()
        end)
    end

    local function doSearch(query)
        query = H.trim(query)
        if query == "" then return end
        H.work("Searching Wikipedia (" .. lang .. ")...", function() return search(lang, query) end, function(res, err)
            if not res then H.info("Search failed:\n" .. tostring(err), 6); return end
            if #res == 0 then H.info("No results for \"" .. query .. "\"."); return end
            local items = {}
            local m
            for _i, r in ipairs(res) do
                items[#items + 1] = { text = r.title .. ((r.desc ~= "") and ("\n" .. r.desc) or ""),
                    callback = function()
                        UIManager:close(m)
                        openArticle(lang, r.title)
                    end }
            end
            m = H.menu{ title = "Results: " .. query, items = items, per_page = 7, font_size = 26 }
        end)
    end

    local function chooseLang()
        local items = {}
        local m
        for _i, code in ipairs(langs) do
            items[#items + 1] = { text = langLabel(code), mandatory = (code == lang) and "selected" or "",
                bold = (code == lang),
                callback = function()
                    lang = code
                    save()
                    UIManager:close(m)
                    H.refill(main, "Wikipedia", buildMain())
                end,
                hold_callback = function()
                    if #langs > 1 then
                        H.confirm("Remove language \"" .. code .. "\" from the list?", function()
                            for i, c in ipairs(langs) do if c == code then table.remove(langs, i) break end end
                            if lang == code then lang = langs[1] end
                            save()
                            UIManager:close(m)
                            H.refill(main, "Wikipedia", buildMain())
                            chooseLang()
                        end, "Remove")
                    end
                end }
        end
        items[#items + 1] = { text = "Add language code...", bold = true, callback = function()
            H.input("Language code", "e.g. de, es, it, simple", function(t)
                t = H.trim(t):lower()
                if not t:match("^[a-z][a-z%-]*$") or #t > 12 then
                    H.info("Invalid language code.")
                    return
                end
                for _i, c in ipairs(langs) do if c == t then t = nil break end end
                if t then langs[#langs + 1] = t; lang = t end
                save()
                UIManager:close(m)
                H.refill(main, "Wikipedia", buildMain())
            end)
        end }
        items[#items + 1] = { text = "Back", callback = function() UIManager:close(m) end }
        m = H.menu{ title = "Language (hold to remove)", items = items, per_page = 8, font_size = 28 }
    end

    local function showHistory()
        if #history == 0 then H.info("No history yet."); return end
        local items = {}
        local m
        for _i, h in ipairs(history) do
            items[#items + 1] = { text = h.title, mandatory = h.lang, callback = function()
                UIManager:close(m)
                openArticle(h.lang, h.title)
            end }
        end
        items[#items + 1] = { text = "Clear history", bold = true, callback = function()
            H.confirm("Clear reading history?", function()
                for i = #history, 1, -1 do history[i] = nil end
                save()
                UIManager:close(m)
                H.refill(main, "Wikipedia", buildMain())
            end, "Clear")
        end }
        m = H.menu{ title = "History (last " .. MAX_HISTORY .. ")", items = items, per_page = 8, font_size = 26 }
    end

    buildMain = function()
        return {
            { text = "Search...", bold = true, callback = function()
                H.input("Search Wikipedia (" .. lang .. ")", "search term", doSearch)
            end },
            { text = "Random article", bold = true, callback = function()
                H.work("Picking a random article...", function() return randomTitle(lang) end, function(t, err)
                    if not t then H.info("Failed:\n" .. tostring(err), 6); return end
                    openArticle(lang, t)
                end)
            end },
            { text = "Language", mandatory = langLabel(lang), callback = chooseLang },
            { text = "History", mandatory = #history .. ((#history == 1) and " article" or " articles"), callback = showHistory },
            { text = "Exit", bold = true, callback = on_close },
        }
    end

    main = H.menu{ title = "Wikipedia", items = buildMain(), on_close = on_close, per_page = 8, font_size = 30 }
end)

return WidgetContainer:extend{ name = "kt_wiki", is_doc_only = false }
