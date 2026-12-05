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

-- ===== GitHub repo viewer (unauthenticated: 60 requests/hour) =====
local API = "https://api.github.com"
local TTL = 900 -- seconds a cached response is considered fresh
local MAX_CACHE = 14
local MAX_README = 60000
local UA = "kobotools/1.0 (KOReader on Kobo; +https://github.com)"

-- GET against the GitHub API. raw=true asks for the raw README text.
-- Returns body, nil on success; nil, friendly_message, code on failure. Never throws.
local function ghGet(path, raw)
    local ok, body, err, code = pcall(function()
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local url = API .. path
        local hdrs = {
            ["User-Agent"] = UA,
            ["Accept"] = raw and "application/vnd.github.raw" or "application/vnd.github+json",
            ["Accept-Encoding"] = "identity",
        }
        for _hop = 1, 4 do
            local http = require("ssl.https")
            local sink = {}
            socketutil:set_timeout(12, 40)
            local r, c, rh = http.request{ url = url, method = "GET", headers = hdrs, sink = socketutil.table_sink(sink) }
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(c), 0 end
            rh = rh or {}
            local text = table.concat(sink)
            if c == 301 or c == 302 or c == 307 or c == 308 then
                if not rh.location then return nil, "bad redirect", c end
                url = rh.location
            elseif c == 200 then
                return text, nil, 200
            elseif c == 403 or c == 429 then
                if rh["x-ratelimit-remaining"] == "0" or text:lower():find("rate limit", 1, true) or c == 429 then
                    local when = tonumber(rh["x-ratelimit-reset"])
                    local msg = "GitHub's limit for anonymous use (60 requests per hour) has been reached."
                    if when then msg = msg .. "\nTry again after " .. os.date("%H:%M", when) .. "." end
                    return nil, msg, 403
                end
                return nil, "GitHub refused the request (HTTP 403).", 403
            elseif c == 404 then
                return nil, "Not found. Check the owner/repo spelling (private repos need a login).", 404
            else
                return nil, "HTTP " .. tostring(c), c
            end
        end
        return nil, "too many redirects", 0
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(body), 0
    end
    return body, err, code
end

local function ghJSON(path)
    local body, err = ghGet(path, false)
    if not body then return nil, err end
    local ok, data = pcall(function() return require("json").decode(body) end)
    if not ok or type(data) ~= "table" then return nil, "bad response" end
    return data
end

local function s(v)
    if type(v) == "string" then return v end
    return nil
end

local function dateOf(iso)
    return tostring(iso or ""):match("^(%d%d%d%d%-%d%d%-%d%d)") or "?"
end

local function short(n)
    n = tonumber(n) or 0
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    if n >= 1000 then return string.format("%.1fk", n / 1000) end
    return tostring(n)
end

-- Parse "owner/repo", "github.com/owner/repo(.git)", "https://github.com/owner/repo/issues" -> owner, repo
local function parseRepo(txt)
    txt = H.trim(txt):gsub("^https?://", ""):gsub("^www%.", ""):gsub("^github%.com/", "")
    local o, r = txt:match("^([%w%-%._]+)/([%w%-%._]+)")
    if not o then return nil end
    r = r:gsub("%.git$", "")
    if r == "" then return nil end
    return o, r
end

-- Markdown -> readable plain text (headings underlined/uppercased, noise removed).
local HTMLTAGS = { img = 1, p = 1, a = 1, br = 1, div = 1, picture = 1, source = 1, details = 1, summary = 1,
    h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1, sub = 1, sup = 1, b = 1, i = 1, em = 1, strong = 1,
    span = 1, table = 1, tr = 1, td = 1, th = 1, thead = 1, tbody = 1, center = 1, ul = 1, ol = 1, li = 1,
    hr = 1, kbd = 1, code = 1, pre = 1, svg = 1, path = 1, blockquote = 1 }

local function mdToText(md)
    md = (md or ""):gsub("\r", ""):gsub("<!%-%-.-%-%->", "")
    local out = {}
    local infence = false
    for line in (md .. "\n"):gmatch("(.-)\n") do
        if line:match("^%s*```") or line:match("^%s*~~~") then
            infence = not infence
            out[#out + 1] = ""
        elseif infence then
            out[#out + 1] = "    " .. line
        else
            local ln = line
            ln = ln:gsub("<(/?)(%a[%w]*)[^>]*>", function(sl, name)
                local n = name:lower()
                if HTMLTAGS[n] then
                    if n == "br" or n == "p" or n == "div" or n == "tr" or n == "li" or n:match("^h%d$") then return "\n" end
                    return ""
                end
            end)
            ln = ln:gsub("!%[([^%]]*)%]%b()", "")         -- images
            ln = ln:gsub("!%[([^%]]*)%]%b[]", "")
            ln = ln:gsub("%[%]%b[]", ""):gsub("%[%]%b()", "") -- emptied badge links
            ln = ln:gsub("%[([^%]]*)%]%b()", "%1")        -- [text](url) -> text
            ln = ln:gsub("%[([^%]]+)%]%[[^%]]*%]", "%1")  -- [text][ref] -> text
            ln = ln:gsub("%*%*(.-)%*%*", "%1"):gsub("__(.-)__", "%1")
            ln = ln:gsub("`", "")
            ln = H.decodeEntities(ln)
            local hashes, title = ln:match("^%s*(#+)%s+(.-)%s*#*%s*$")
            if hashes and #hashes <= 6 then
                title = H.trim(title)
                if #hashes == 1 then
                    out[#out + 1] = ""
                    out[#out + 1] = title:upper()
                    out[#out + 1] = string.rep("=", math.min(40, math.max(8, #title)))
                elseif #hashes == 2 then
                    out[#out + 1] = ""
                    out[#out + 1] = title
                    out[#out + 1] = string.rep("-", math.min(40, math.max(8, #title)))
                else
                    out[#out + 1] = ""
                    out[#out + 1] = "[ " .. title .. " ]"
                end
            elseif ln:match("^%s*%[[^%]]+%]:%s*%S+") then
                -- reference definition: drop
            elseif ln:match("^%s*[%-%*_][%-%*_%s]+$") and #H.trim(ln) >= 3 and not ln:match("^%s*[%-%*]%s") then
                out[#out + 1] = string.rep("-", 30)
            elseif ln:match("^%s*|") then
                if not ln:match("^[%s|:%-]+$") then
                    local t = ln:gsub("^%s*|", ""):gsub("|%s*$", ""):gsub("%s*|%s*", "  |  ")
                    out[#out + 1] = H.trim(t)
                end
            else
                out[#out + 1] = ln
            end
        end
    end
    local text = table.concat(out, "\n")
    text = text:gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", "")
    if #text > MAX_README then text = text:sub(1, MAX_README) .. "\n\n... (truncated)" end
    return text
end

H.register("github", function(on_close)
    local S = H.settings("github")
    local cache = S:readSetting("cache") or {}     -- key -> { at, data }
    local recent = S:readSetting("recent") or {}   -- list of "owner/repo"
    local menu

    local function save()
        S:saveSetting("cache", cache)
        S:saveSetting("recent", recent)
        S:flush()
    end

    local function cacheGet(key)
        local e = cache[key]
        if e and os.time() - (e.at or 0) < TTL then return e.data end
        return nil, e and e.data or nil -- (fresh, stale)
    end

    local function cachePut(key, data)
        local cnt, oldest, ot = 0, nil, math.huge
        for k, e in pairs(cache) do
            cnt = cnt + 1
            if (e.at or 0) < ot then oldest, ot = k, e.at or 0 end
        end
        if cnt >= MAX_CACHE and not cache[key] and oldest then cache[oldest] = nil end
        cache[key] = { at = os.time(), data = data }
        save()
    end

    -- Fetch (with cache) then hand the data to done(data, stale). fetcher() returns data or nil, err.
    local function getCached(key, label, fetcher, done, on_fail)
        local fresh, stale = cacheGet(key)
        if fresh then return done(fresh, false) end
        H.work("Loading " .. label .. "...", fetcher, function(data, err)
            if not data then
                if stale then
                    H.info(tostring(err) .. "\nShowing the cached copy.", 5)
                    return done(stale, true)
                end
                H.info(tostring(err), 6)
                if on_fail then on_fail() end
                return
            end
            cachePut(key, data)
            done(data, false)
        end)
    end

    local showHome, showRepo, openRepo

    local function addRecent(full)
        for i = #recent, 1, -1 do
            if recent[i]:lower() == full:lower() then table.remove(recent, i) end
        end
        table.insert(recent, 1, full)
        while #recent > 10 do table.remove(recent) end
        save()
    end

    local function showReadme(o, r)
        local full = o .. "/" .. r
        getCached("readme:" .. full:lower(), "README", function()
            local body, err, code = ghGet("/repos/" .. full .. "/readme", true)
            if not body then
                if code == 404 then return nil, "This repository has no README." end
                return nil, err
            end
            return mdToText(body)
        end, function(text, stale)
            H.viewer("README: " .. full .. (stale and " (cached)" or ""), text, { font_size = 24 })
        end)
    end

    local function showReleases(o, r, repo)
        local full = o .. "/" .. r
        getCached("rel:" .. full:lower(), "releases", function()
            local data, err = ghJSON("/repos/" .. full .. "/releases?per_page=10")
            if not data then return nil, err end
            local list = {}
            for _i, x in ipairs(data) do
                if type(x) == "table" and #list < 10 then
                    list[#list + 1] = {
                        name = s(x.name) ~= "" and s(x.name) or nil, tag = s(x.tag_name) or "?",
                        date = dateOf(x.published_at or x.created_at), pre = x.prerelease and true or false,
                        draft = x.draft and true or false, body = mdToText(s(x.body) or ""):sub(1, 6000),
                        by = type(x.author) == "table" and s(x.author.login) or nil,
                    }
                end
            end
            return list
        end, function(list, stale)
            local rows = {}
            rows[#rows + 1] = { text = "<< Back to " .. full, bold = true, callback = function() showRepo(o, r, repo) end }
            for _i, x in ipairs(list) do
                local title = (x.name and x.name ~= x.tag) and (x.name .. "  (" .. x.tag .. ")") or x.tag
                rows[#rows + 1] = {
                    text = title .. (x.pre and "  [pre-release]" or ""),
                    mandatory = x.date,
                    callback = function()
                        H.viewer(x.tag, title .. "\nReleased " .. x.date .. (x.pre and " (pre-release)" or "") ..
                            "\n" .. string.rep("-", 30) .. "\n" .. (x.body ~= "" and x.body or "(no release notes)"),
                            { font_size = 24 })
                    end,
                }
            end
            if #list == 0 then
                rows[#rows + 1] = { text = "No releases published.", dim = true, select_enabled = false }
            end
            rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
            H.refill(menu, "Releases" .. (stale and " (cached)" or ""), rows)
        end)
    end

    local function showIssues(o, r, repo)
        local full = o .. "/" .. r
        getCached("iss:" .. full:lower(), "issues", function()
            local data, err = ghJSON("/repos/" .. full .. "/issues?state=open&per_page=30&sort=created&direction=desc")
            if not data then return nil, err end
            local list = {}
            for _i, x in ipairs(data) do
                if type(x) == "table" and not x.pull_request and #list < 10 then
                    local labels = {}
                    for _j, lb in ipairs(type(x.labels) == "table" and x.labels or {}) do
                        if type(lb) == "table" and s(lb.name) then labels[#labels + 1] = lb.name end
                    end
                    list[#list + 1] = {
                        n = tonumber(x.number) or 0, title = s(x.title) or "(untitled)",
                        by = type(x.user) == "table" and s(x.user.login) or "?", date = dateOf(x.created_at),
                        comments = tonumber(x.comments) or 0, labels = labels,
                        body = mdToText(s(x.body) or ""):sub(1, 5000),
                    }
                end
            end
            return list
        end, function(list, stale)
            local rows = {}
            rows[#rows + 1] = { text = "<< Back to " .. full, bold = true, callback = function() showRepo(o, r, repo) end }
            for _i, x in ipairs(list) do
                rows[#rows + 1] = {
                    text = "#" .. x.n .. "  " .. x.title ..
                        (#x.labels > 0 and ("  [" .. table.concat(x.labels, ", ") .. "]") or ""),
                    mandatory = x.date:sub(3) .. (x.comments > 0 and ("  " .. x.comments .. "c") or ""),
                    callback = function()
                        H.viewer("Issue #" .. x.n, "#" .. x.n .. "  " .. x.title .. "\nOpened by " .. x.by .. " on " .. x.date ..
                            ", " .. x.comments .. " comments" .. (#x.labels > 0 and ("\nLabels: " .. table.concat(x.labels, ", ")) or "") ..
                            "\n" .. string.rep("-", 30) .. "\n" .. (x.body ~= "" and x.body or "(no description)"),
                            { font_size = 24 })
                    end,
                }
            end
            if #list == 0 then
                rows[#rows + 1] = { text = "No open issues.", dim = true, select_enabled = false }
            end
            rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
            H.refill(menu, "Open issues" .. (stale and " (cached)" or ""), rows)
        end)
    end

    showRepo = function(o, r, repo, stale)
        local full = repo.full or (o .. "/" .. r)
        local rows = {}
        rows[#rows + 1] = { text = repo.desc ~= "" and repo.desc or "(no description)", select_enabled = false }
        rows[#rows + 1] = { text = string.format("Stars %s  |  Forks %s  |  Issues %s",
            short(repo.stars), short(repo.forks), short(repo.issues)), bold = true, select_enabled = false }
        rows[#rows + 1] = { text = "Language: " .. (repo.lang or "n/a") ..
            (repo.license and ("  |  License: " .. repo.license) or ""), select_enabled = false }
        rows[#rows + 1] = { text = "Last push " .. repo.pushed .. (repo.archived and "  |  ARCHIVED" or ""),
            select_enabled = false }
        rows[#rows + 1] = { text = "README", bold = true, callback = function() showReadme(o, r) end }
        rows[#rows + 1] = { text = "Latest releases", bold = true, callback = function() showReleases(o, r, repo) end }
        rows[#rows + 1] = { text = "Open issues" .. (repo.issues > 0 and (" (" .. short(repo.issues) .. ")") or ""),
            bold = true, callback = function() showIssues(o, r, repo) end }
        rows[#rows + 1] = { text = "Reload", callback = function()
            cache["repo:" .. full:lower()] = nil
            openRepo(o, r)
        end }
        rows[#rows + 1] = { text = "<< Other repositories", bold = true, callback = function() showHome() end }
        rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
        H.refill(menu, full .. (stale and " (cached)" or ""), rows)
    end

    openRepo = function(o, r)
        local key = "repo:" .. (o .. "/" .. r):lower()
        getCached(key, o .. "/" .. r, function()
            local d, err = ghJSON("/repos/" .. o .. "/" .. r)
            if not d then return nil, err end
            if not d.full_name then return nil, "Not a repository." end
            return {
                full = s(d.full_name) or (o .. "/" .. r), desc = s(d.description) or "",
                stars = tonumber(d.stargazers_count) or 0, forks = tonumber(d.forks_count) or 0,
                issues = tonumber(d.open_issues_count) or 0, lang = s(d.language),
                license = type(d.license) == "table" and (s(d.license.spdx_id) or s(d.license.name)) or nil,
                pushed = dateOf(d.pushed_at), archived = d.archived and true or false,
            }
        end, function(repo, stale)
            -- use the canonical capitalisation GitHub reports
            local co, cr = repo.full:match("^([^/]+)/(.+)$")
            co, cr = co or o, cr or r
            addRecent(co .. "/" .. cr)
            showRepo(co, cr, repo, stale)
        end, function() showHome() end)
    end

    local function askRepo()
        H.input("Open repository", "owner/repo, e.g. koreader/koreader", function(txt)
            local o, r = parseRepo(txt)
            if not o then return H.info("Enter a repository as owner/repo.", 4) end
            openRepo(o, r)
        end)
    end

    showHome = function()
        local rows = {}
        rows[#rows + 1] = { text = "Open owner/repo...", bold = true, callback = askRepo }
        if #recent > 0 then
            rows[#rows + 1] = { text = "Recent repositories", dim = true, select_enabled = false }
        end
        for _i, full in ipairs(recent) do
            local o, r = full:match("^([^/]+)/(.+)$")
            if o then
                rows[#rows + 1] = { text = full, callback = function() openRepo(o, r) end,
                    hold_callback = function()
                        H.confirm("Remove " .. full .. " from recent?", function()
                            for j = #recent, 1, -1 do if recent[j] == full then table.remove(recent, j) end end
                            save()
                            showHome()
                        end, "Remove")
                    end }
            end
        end
        if #recent == 0 then
            rows[#rows + 1] = { text = "No recent repositories yet. Tap above and enter e.g. koreader/koreader.", dim = true, select_enabled = false }
        else
            rows[#rows + 1] = { text = "(hold a repo to remove it)", dim = true, select_enabled = false }
        end
        rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
        H.refill(menu, "GitHub", rows)
    end

    menu = H.menu{ title = "GitHub", items = {
        { text = "Loading...", dim = true, select_enabled = false },
        { text = "Exit", bold = true, callback = on_close },
    }, on_close = on_close, per_page = 7, font_size = 26, mandatory_font_size = 22, max_lines = 6 }
    UIManager:nextTick(function()
        showHome()
        -- Test hooks for the desktop harness: KT_GH_REPO=owner/repo opens it; KT_GH_VIEW=readme|releases|issues.
        local tr = os.getenv("KT_GH_REPO")
        if tr and tr ~= "" then
            local o, r = parseRepo(tr)
            if o then
                openRepo(o, r)
                local v = os.getenv("KT_GH_VIEW")
                if v and v ~= "" then
                    UIManager:scheduleIn(4, function()
                        local repo = cache["repo:" .. (o .. "/" .. r):lower()]
                        repo = repo and repo.data
                        if v == "readme" then showReadme(o, r)
                        elseif v == "releases" and repo then showReleases(o, r, repo)
                        elseif v == "issues" and repo then showIssues(o, r, repo) end
                    end)
                end
            end
        end
    end)
end)

return WidgetContainer:extend{ name = "kt_github", is_doc_only = false }
