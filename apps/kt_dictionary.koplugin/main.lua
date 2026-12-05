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

local API = "https://api.dictionaryapi.dev/api/v2/entries/en/"
local MAX_CACHE = 300
local MAX_HIST = 40

local function normWord(w)
    w = H.trim(w):lower()
    w = w:gsub("%s+", " ")
    return w
end

local function str(v)
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

-- Reduce the API reply (array of entries) to a compact table that is cheap to cache.
local function simplify(data, word)
    local out = { word = word, phonetic = nil, meanings = {}, t = os.time() }
    for _i, e in ipairs(data) do
        if type(e) == "table" then
            out.word = str(e.word) or out.word
            if not out.phonetic then
                out.phonetic = str(e.phonetic)
                if not out.phonetic then
                    for _j, p in ipairs(e.phonetics or {}) do
                        if type(p) == "table" and str(p.text) then out.phonetic = p.text break end
                    end
                end
            end
            for _j, m in ipairs(e.meanings or {}) do
                if type(m) == "table" then
                    local mm = { pos = str(m.partOfSpeech) or "other", defs = {}, syn = {} }
                    local seen = {}
                    local function addSyn(list, into, cap)
                        if type(list) ~= "table" then return end
                        for _k, s in ipairs(list) do
                            if type(s) == "string" and not seen[s] and #into < cap then
                                seen[s] = true
                                into[#into + 1] = s
                            end
                        end
                    end
                    addSyn(m.synonyms, mm.syn, 12)
                    for _k, d in ipairs(m.definitions or {}) do
                        if type(d) == "table" and str(d.definition) and #mm.defs < 8 then
                            local dd = { d = d.definition, ex = str(d.example), syn = {} }
                            local ds = {}
                            if type(d.synonyms) == "table" then
                                for _l, s in ipairs(d.synonyms) do
                                    if type(s) == "string" and #ds < 6 then ds[#ds + 1] = s end
                                end
                            end
                            dd.syn = ds
                            addSyn(d.synonyms, mm.syn, 12)
                            mm.defs[#mm.defs + 1] = dd
                        end
                    end
                    if #mm.defs > 0 then out.meanings[#out.meanings + 1] = mm end
                end
            end
        end
    end
    return out
end

local function render(ent)
    local L = {}
    L[#L + 1] = ent.word .. (ent.phonetic and ("    " .. ent.phonetic) or "")
    L[#L + 1] = string.rep("=", 22)
    for _i, m in ipairs(ent.meanings) do
        L[#L + 1] = ""
        L[#L + 1] = m.pos:upper()
        L[#L + 1] = string.rep("-", 20)
        for n, d in ipairs(m.defs) do
            L[#L + 1] = n .. ". " .. d.d
            if d.ex then L[#L + 1] = '     e.g. "' .. d.ex .. '"' end
            if #d.syn > 0 then L[#L + 1] = "     syn: " .. table.concat(d.syn, ", ") end
        end
        if #m.syn > 0 then
            L[#L + 1] = ""
            L[#L + 1] = "Synonyms: " .. table.concat(m.syn, ", ")
        end
    end
    if #ent.meanings == 0 then L[#L + 1] = "\n(no definitions)" end
    L[#L + 1] = ""
    L[#L + 1] = "Source: dictionaryapi.dev (Wiktionary)"
    return table.concat(L, "\n")
end

H.register("dictionary", function(on_close)
    local TextViewer = require("ui/widget/textviewer")
    local S = H.settings("dictionary")
    local words = S:readSetting("words") or {}
    local hist = S:readSetting("history") or {}
    local home

    local function save()
        S:saveSetting("words", words)
        S:saveSetting("history", hist)
        S:flush()
    end

    local function touch(word)
        for i = #hist, 1, -1 do
            if hist[i] == word then table.remove(hist, i) end
        end
        table.insert(hist, 1, word)
        while #hist > MAX_HIST do table.remove(hist) end
    end

    local function evict()
        local n, oldest, oldest_t = 0, nil, math.huge
        for w, e in pairs(words) do
            n = n + 1
            if (e.t or 0) < oldest_t then oldest, oldest_t = w, e.t or 0 end
        end
        if n > MAX_CACHE and oldest then words[oldest] = nil end
    end

    local lookup, buildItems

    local function refreshHome()
        if home then H.refill(home, "Dictionary", buildItems()) end
    end

    local function present(ent, from_cache)
        local v
        v = TextViewer:new{
            title = ent.word .. (from_cache and "  (offline copy)" or ""),
            text = render(ent),
            width = Screen:getWidth(),
            height = Screen:getHeight(),
            text_type = "general",
            text_types = { general = { monospace_font = false, font_size = 26, justified = false } },
            buttons_table = {{
                { text = "New word", callback = function()
                    UIManager:close(v)
                    H.input("Look up a word", "word or phrase", function(t) lookup(t) end)
                end },
                { text = "Refresh", callback = function()
                    UIManager:close(v)
                    lookup(ent.word, true)
                end },
            }},
            add_default_buttons = true,
            auto_para_direction = true,
        }
        UIManager:show(v)
    end

    lookup = function(word, force)
        word = normWord(word or "")
        if word == "" then return end
        local ent = words[word]
        if ent and not force then
            touch(word)
            save()
            refreshHome()
            return present(ent, true)
        end
        H.work("Looking up '" .. word .. "'...", function()
            local body, err = H.fetch(API .. H.urlencode(word))
            if not body then
                if err == "HTTP 404" then return nil, "No definitions found for '" .. word .. "'." end
                return nil, "Could not reach the dictionary (" .. tostring(err) .. ")."
            end
            local ok, data = pcall(function() return require("json").decode(body) end)
            if not ok or type(data) ~= "table" or not data[1] then
                return nil, "Unexpected reply for '" .. word .. "'."
            end
            return simplify(data, word)
        end, function(res, msg)
            if not res then
                if ent then
                    H.info(msg .. "\nShowing the offline copy.", 4)
                    return present(ent, true)
                end
                return H.info(msg, 5)
            end
            words[word] = res
            evict()
            touch(word)
            save()
            refreshHome()
            present(res, false)
        end)
    end

    buildItems = function()
        local items = {}
        items[#items + 1] = { text = "Look up a word...", bold = true, callback = function()
            H.input("Look up a word", "word or phrase", function(t) lookup(t) end)
        end }
        if #hist == 0 then
            items[#items + 1] = { text = "No lookups yet. Tap above to start.", dim = true, select_enabled = false }
        else
            for _i, w in ipairs(hist) do
                local e = words[w]
                local pos = e and e.meanings[1] and e.meanings[1].pos or ""
                items[#items + 1] = {
                    text = w,
                    mandatory = pos,
                    callback = function() lookup(w) end,
                    hold_callback = function()
                        H.confirm("Remove '" .. w .. "' from history and offline cache?", function()
                            for i = #hist, 1, -1 do if hist[i] == w then table.remove(hist, i) end end
                            words[w] = nil
                            save()
                            refreshHome()
                        end, "Remove")
                    end,
                }
            end
            items[#items + 1] = { text = "Clear history and cache", callback = function()
                H.confirm("Clear all recent lookups and the offline cache?", function()
                    words, hist = {}, {}
                    save()
                    refreshHome()
                end, "Clear")
            end }
        end
        items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
        return items
    end

    home = H.menu{ title = "Dictionary", items = buildItems(), on_close = on_close, per_page = 8, font_size = 28 }

    -- Test hook for the desktop harness: auto-look-up a word on start.
    local tw = os.getenv("KT_DICT_WORD")
    if tw and tw ~= "" then
        UIManager:scheduleIn(1, function() lookup(tw) end)
    end
end)

return WidgetContainer:extend{ name = "kt_dictionary", is_doc_only = false }
