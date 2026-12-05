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

local START = "gemini://geminiprotocol.net/"
local MAX_BODY = 1024 * 1024 -- bytes
local MAX_REDIRECTS = 5
local CHUNK = 380             -- max characters per rendered text row

---------------------------------------------------------------------------
-- URL helpers
---------------------------------------------------------------------------
local function trim(s) return H.trim(s) end

local function splitURL(u)
    local rest = u:match("^gemini://(.*)$")
    if not rest then return nil end
    rest = rest:gsub("#.*$", "")
    local auth, tail = rest:match("^([^/?]*)(.*)$")
    auth = auth:gsub("^.*@", "")
    local host, port = auth:match("^%[(.-)%]:?(%d*)$")
    if not host then host, port = auth:match("^(.-):(%d+)$") end
    if not host then host, port = auth, "" end
    local path, query = tail:match("^([^?]*)%??(.*)$")
    if path == "" then path = "/" end
    if host == "" then return nil end
    return { host = host:lower(), port = tonumber(port) or 1965, path = path, query = query }
end

local function buildURL(p)
    local h = p.host:find(":") and ("[" .. p.host .. "]") or p.host
    return "gemini://" .. h .. (p.port ~= 1965 and (":" .. p.port) or "") .. p.path ..
        ((p.query and p.query ~= "") and ("?" .. p.query) or "")
end

local function normPath(path)
    local out = {}
    local trailing = path:sub(-1) == "/"
    for seg in path:gmatch("[^/]+") do
        if seg == ".." then out[#out] = nil
        elseif seg ~= "." then out[#out + 1] = seg end
    end
    local r = "/" .. table.concat(out, "/")
    if trailing and r ~= "/" then r = r .. "/" end
    if (path:match("/%.%.?$")) and r:sub(-1) ~= "/" then r = r .. "/" end
    return r
end

local function normalize(u)
    local p = splitURL(u)
    if not p then return u end
    p.path = normPath(p.path)
    return buildURL(p)
end

-- Resolve a (possibly relative) link against a base gemini URL.
local function resolve(base, ref)
    ref = trim(ref)
    if ref:find("^%a[%w+.%-]*:") then
        if ref:find("^gemini://") then return normalize(ref) end
        return ref
    end
    local b = splitURL(base)
    if not b then return ref end
    if ref:find("^//") then return normalize("gemini:" .. ref) end
    ref = ref:gsub("#.*$", "")
    local path, query = ref:match("^([^?]*)%??(.*)$")
    if ref:find("^%?") then
        return buildURL{ host = b.host, port = b.port, path = b.path, query = query }
    end
    if path:find("^/") then
        -- absolute path
    else
        local dir = b.path:match("^(.*/)") or "/"
        path = dir .. path
    end
    return buildURL{ host = b.host, port = b.port, path = normPath(path), query = query }
end

local function shortURL(u, n)
    u = u:gsub("^gemini://", "")
    n = n or 48
    if #u > n then u = u:sub(1, n - 3) .. "..." end
    return u
end

---------------------------------------------------------------------------
-- Gemini transport (TLS via luasec, TOFU: certificate not verified)
---------------------------------------------------------------------------
local function request(url)
    local p = splitURL(url)
    if not p then return nil, "not a gemini URL: " .. tostring(url) end
    local socket = require("socket")
    local ssl = require("ssl")
    local tcp = socket.tcp()
    tcp:settimeout(10)
    local ok, err = tcp:connect(p.host, p.port)
    if not ok then
        pcall(function() tcp:close() end)
        if tostring(err):find("progress") or tostring(err):find("timeout") then err = "timed out" end
        return nil, "connection failed: " .. tostring(err)
    end
    local conn, werr = ssl.wrap(tcp, { mode = "client", protocol = "any", verify = "none", options = { "all" } })
    if not conn then
        pcall(function() tcp:close() end)
        return nil, "TLS setup failed: " .. tostring(werr)
    end
    if not p.host:find("^[%d%.:]+$") then pcall(function() conn:sni(p.host) end) end
    conn:settimeout(15)
    local hok, herr = conn:dohandshake()
    if not hok then
        pcall(function() conn:close() end)
        return nil, "TLS handshake failed: " .. tostring(herr)
    end
    local fp
    pcall(function()
        local cert = conn:getpeercertificate()
        if cert then fp = cert:digest("sha256") end
    end)
    local sent, serr = conn:send(url .. "\r\n")
    if not sent then
        pcall(function() conn:close() end)
        return nil, "send failed: " .. tostring(serr)
    end
    local buf, total = {}, 0
    local deadline = os.time() + 45
    while true do
        local data, rerr, partial = conn:receive(8192)
        local got = data or partial
        if got and #got > 0 then
            buf[#buf + 1] = got
            total = total + #got
        end
        if not data then
            if rerr == "timeout" and total == 0 then
                pcall(function() conn:close() end)
                return nil, "timed out waiting for the server"
            end
            break
        end
        if total > MAX_BODY or os.time() > deadline then break end
    end
    pcall(function() conn:close() end)
    local raw = table.concat(buf)
    local nl = raw:find("\r?\n")
    if not nl then return nil, "malformed response (no header)" end
    local header = raw:sub(1, nl - 1)
    local body = raw:sub(nl):gsub("^\r?\n", "", 1)
    local status = tonumber(header:sub(1, 2))
    if not status then return nil, "malformed response header" end
    return { status = status, meta = trim(header:sub(3)), body = body, fp = fp, host = p.host, port = p.port,
        truncated = total > MAX_BODY }
end

-- Fetch following up to MAX_REDIRECTS 3x redirects. Returns res (res.url = final URL) or nil, err.
local function gfetch(url)
    local seen = {}
    local cur = url
    local last_fp, last_host
    for _hop = 0, MAX_REDIRECTS do
        if seen[cur] then return nil, "redirect loop" end
        seen[cur] = true
        local res, err = request(cur)
        if not res then return nil, err end
        res.url = cur
        res.hops = _hop
        if res.status >= 30 and res.status < 40 then
            local target = resolve(cur, res.meta)
            if not target:find("^gemini://") then
                res.external = target
                return res
            end
            cur = target
        else
            return res
        end
    end
    return nil, "too many redirects"
end

---------------------------------------------------------------------------
-- Gemtext -> rows
---------------------------------------------------------------------------
local function chunkText(t, n)
    local out = {}
    t = t:gsub("%s+", " ")
    while #t > n do
        local cut = t:sub(1, n):match("^.*()%s") or n
        out[#out + 1] = trim(t:sub(1, cut))
        t = trim(t:sub(cut + 1))
    end
    if t ~= "" then out[#out + 1] = t end
    return out
end

local function parseGemtext(body)
    local rows = {}
    local pre, para = nil, nil
    local title
    local function flush()
        if para then
            for _i, c in ipairs(chunkText(para, CHUNK)) do rows[#rows + 1] = { kind = "text", text = c } end
            para = nil
        end
    end
    body = body:gsub("\r", "")
    for line in (body .. "\n"):gmatch("(.-)\n") do
        if line:sub(1, 3) == "```" then
            flush()
            if pre then
                rows[#rows + 1] = { kind = "pre", lines = pre.lines, alt = pre.alt }
                pre = nil
            else
                pre = { lines = {}, alt = trim(line:sub(4)) }
            end
        elseif pre then
            pre.lines[#pre.lines + 1] = line
        elseif line:sub(1, 2) == "=>" then
            flush()
            local rest = trim(line:sub(3))
            local u, label = rest:match("^(%S+)%s*(.*)$")
            if u then rows[#rows + 1] = { kind = "link", url = u, label = label ~= "" and label or u } end
        elseif line:match("^#+") then
            flush()
            local hashes, txt = line:match("^(#+)%s*(.*)$")
            if #hashes > 3 then hashes = "###" end
            rows[#rows + 1] = { kind = "h", level = #hashes, text = txt }
            if not title and txt ~= "" then title = txt end
        elseif line:sub(1, 2) == "* " then
            flush()
            rows[#rows + 1] = { kind = "list", text = trim(line:sub(2)) }
        elseif line:sub(1, 1) == ">" then
            flush()
            rows[#rows + 1] = { kind = "quote", text = trim(line:sub(2)) }
        elseif trim(line) == "" then
            flush()
        else
            para = para and (para .. " " .. trim(line)) or trim(line)
        end
    end
    flush()
    if pre then rows[#rows + 1] = { kind = "pre", lines = pre.lines, alt = pre.alt } end
    return rows, title
end

local function parsePlain(body)
    local rows = {}
    local block = {}
    local function flush()
        if #block > 0 then
            rows[#rows + 1] = { kind = "pre", lines = block, alt = "" }
            block = {}
        end
    end
    for line in (body:gsub("\r", "") .. "\n"):gmatch("(.-)\n") do
        block[#block + 1] = line
        if #block >= 40 then flush() end
    end
    flush()
    return rows
end

---------------------------------------------------------------------------
-- App
---------------------------------------------------------------------------
H.register("gemini", function(on_close)
    local ButtonDialog = require("ui/widget/buttondialog")
    local S = H.settings("gemini")
    local bookmarks = S:readSetting("bookmarks") or {}   -- { {url=, title=} }
    local recent = S:readSetting("recent") or {}         -- { {url=, title=} } newest first
    local known = S:readSetting("known_hosts") or {}     -- "host:port" -> sha256 fingerprint
    local start = os.getenv("KT_GEMINI_URL")
    if not start or start == "" then start = START end

    local cur = nil          -- { url=, title=, rows=, mime= }
    local back = {}          -- stack of urls
    local pages = {}         -- url -> page (memory cache for Back)
    local page_order = {}
    local menu

    local function save()
        S:saveSetting("bookmarks", bookmarks)
        S:saveSetting("recent", recent)
        S:saveSetting("known_hosts", known)
        S:flush()
    end

    local function isBookmarked(url)
        for i, b in ipairs(bookmarks) do if b.url == url then return i end end
    end

    local function remember(page)
        for i = #recent, 1, -1 do if recent[i].url == page.url then table.remove(recent, i) end end
        table.insert(recent, 1, { url = page.url, title = page.title })
        while #recent > 40 do table.remove(recent) end
        save()
    end

    local function cachePage(page)
        if not pages[page.url] then page_order[#page_order + 1] = page.url end
        pages[page.url] = page
        while #page_order > 25 do pages[table.remove(page_order, 1)] = nil end
    end

    local navigate, show, openMenu

    local function askInput(prompt, secret, cb)
        local InputDialog = require("ui/widget/inputdialog")
        local dlg
        dlg = InputDialog:new{
            title = prompt:sub(1, 120),
            input = "",
            text_type = secret and "password" or nil,
            buttons = {{
                { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                { text = "Send", is_enter_default = true, callback = function()
                    local t = dlg:getInputText()
                    UIManager:close(dlg)
                    cb(t)
                end },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    local function viewPre(row)
        local txt = table.concat(row.lines, "\n")
        H.viewer(row.alt ~= "" and row.alt or "Preformatted", txt, { font_size = 20, mono = true })
    end

    local function buildRows(page)
        local rows = {}
        rows[#rows + 1] = { text = "Menu...    (go to URL, bookmarks, history)", bold = true, callback = function() openMenu() end }
        if #back > 0 then
            rows[#rows + 1] = { text = "< Back   " .. shortURL(back[#back], 36), bold = true, callback = function()
                local u = table.remove(back)
                local pg = pages[u]
                if pg then show(pg) else navigate(u, { nopush = true }) end
            end }
        end
        local base = page.url
        local chost = (splitURL(base) or {}).host
        for _i, r in ipairs(page.rows) do
            if r.kind == "h" then
                rows[#rows + 1] = { text = string.rep("#", r.level) .. " " .. r.text, bold = true, select_enabled = false }
            elseif r.kind == "text" then
                rows[#rows + 1] = { text = r.text, select_enabled = false }
            elseif r.kind == "list" then
                rows[#rows + 1] = { text = "* " .. r.text, select_enabled = false }
            elseif r.kind == "quote" then
                rows[#rows + 1] = { text = "| " .. r.text, dim = true, select_enabled = false }
            elseif r.kind == "pre" then
                local prev = {}
                for i = 1, math.min(3, #r.lines) do prev[#prev + 1] = r.lines[i] end
                local alt = r.alt ~= "" and (r.alt .. ": ") or ""
                rows[#rows + 1] = { text = "[" .. alt .. #r.lines .. " preformatted lines - tap to view]  " ..
                    table.concat(prev, " / "):sub(1, 90), dim = true, callback = function() viewPre(r) end }
            elseif r.kind == "link" then
                local target = resolve(base, r.url)
                local ph = splitURL(target)
                local ext = not ph
                rows[#rows + 1] = {
                    text = "> " .. r.label,
                    mandatory = ext and "web" or ((ph.host ~= chost) and ph.host or nil),
                    callback = function()
                        if ext then
                            H.info("External link (not Gemini):\n" .. target, 8)
                        else
                            navigate(target)
                        end
                    end,
                    hold_callback = function() H.info(target, 6) end,
                }
            end
        end
        if #page.rows == 0 then
            rows[#rows + 1] = { text = "(empty page)", dim = true, select_enabled = false }
        end
        rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
        return rows
    end

    show = function(page)
        cur = page
        cachePage(page)
        local title = (page.title and page.title ~= "") and page.title or shortURL(page.url, 40)
        if menu then
            H.refill(menu, title, buildRows(page))
        end
    end

    local function checkCert(res, proceed)
        if not res.fp then return proceed() end
        local key = res.host .. ":" .. res.port
        local old = known[key]
        if not old then
            known[key] = res.fp
            save()
            return proceed()
        end
        if old == res.fp then return proceed() end
        H.confirm("The certificate of " .. key .. " has CHANGED since you last visited.\n\nOld: " ..
            old:sub(1, 23) .. "...\nNew: " .. res.fp:sub(1, 23) .. "...\n\nThis can be normal (renewal) or an attack. Trust the new certificate?",
            function()
                known[key] = res.fp
                save()
                proceed()
            end, "Trust")
    end

    navigate = function(url, opts)
        opts = opts or {}
        if not url:find("^gemini://") then
            return H.info("Only gemini:// addresses are supported.\n" .. url, 6)
        end
        url = normalize(url)
        local p = splitURL(url)
        H.work("Fetching " .. (p and p.host or url) .. "...", function()
            return gfetch(url)
        end, function(res, err)
            if not res then
                return H.info("Could not load\n" .. shortURL(url, 60) .. "\n\n" .. tostring(err), 7)
            end
            local st = res.status
            if res.external then
                return H.info("Redirects to a non-Gemini address:\n" .. res.external, 8)
            end
            if st >= 10 and st < 20 then
                return askInput(res.meta ~= "" and res.meta or "Input", st == 11, function(text)
                    local base = splitURL(res.url)
                    base.query = H.urlencode(text)
                    navigate(buildURL(base))
                end)
            elseif st >= 20 and st < 30 then
                checkCert(res, function()
                    local mime = res.meta ~= "" and res.meta or "text/gemini"
                    local lm = mime:lower()
                    local page = { url = res.url, mime = mime }
                    if lm:find("^text/gemini") then
                        page.rows, page.title = parseGemtext(res.body)
                    elseif lm:find("^text/") then
                        page.rows = parsePlain(res.body)
                        page.title = shortURL(res.url, 40)
                    else
                        return H.info("Unsupported content type:\n" .. mime .. " (" .. #res.body .. " bytes)\n" ..
                            shortURL(res.url, 50), 7)
                    end
                    if res.truncated then
                        page.rows[#page.rows + 1] = { kind = "text", text = "[Page truncated at 1 MB]" }
                    end
                    if cur and not opts.nopush and cur.url ~= page.url then
                        back[#back + 1] = cur.url
                        while #back > 50 do table.remove(back, 1) end
                    end
                    show(page)
                    remember(page)
                end)
            elseif st >= 40 and st < 50 then
                H.info("Temporary failure (" .. st .. ")\n" .. res.meta, 7)
            elseif st >= 50 and st < 60 then
                H.info("Server error (" .. st .. ")\n" .. res.meta, 7)
            elseif st >= 60 and st < 70 then
                H.info("This page needs a client certificate (" .. st .. "), which is not supported.\n" .. res.meta, 8)
            else
                H.info("Unexpected status " .. st .. "\n" .. res.meta, 6)
            end
        end)
    end

    local function listScreen(title, list, removable)
        local sub
        local function build()
            local items = {}
            for _i, b in ipairs(list) do
                items[#items + 1] = {
                    text = ((b.title and b.title ~= "") and (b.title .. "\n") or "") .. shortURL(b.url, 60),
                    callback = function()
                        UIManager:close(sub)
                        navigate(b.url)
                    end,
                    hold_callback = removable and function()
                        H.confirm("Remove this bookmark?\n" .. shortURL(b.url, 50), function()
                            for i = #list, 1, -1 do if list[i] == b then table.remove(list, i) end end
                            save()
                            sub:switchItemTable(title, build())
                        end, "Remove")
                    end or nil,
                }
            end
            if #items == 0 then items[1] = { text = "(empty)", dim = true, select_enabled = false } end
            if removable and #list > 0 then
                items[#items + 1] = { text = "Hold an entry to remove it.", dim = true, select_enabled = false }
            end
            return items
        end
        sub = H.menu{ title = title, items = build(), per_page = 7, font_size = 24, max_lines = 3 }
    end

    local function goToURL()
        H.input("Go to address", "gemini://host/path", function(t)
            t = trim(t)
            if t == "" then return end
            if not t:find("^%a[%w+.%-]*://") then t = "gemini://" .. t end
            navigate(t)
        end, cur and cur.url or "gemini://")
    end

    openMenu = function()
        local dlg
        local function b(text, cb)
            return { { text = text, callback = function() UIManager:close(dlg); cb() end } }
        end
        local marked = cur and isBookmarked(cur.url)
        dlg = ButtonDialog:new{
            title = cur and shortURL(cur.url, 60) or "Gemini",
            buttons = {
                b("Go to address...", goToURL),
                b("Home page", function() back = {}; navigate(start) end),
                b("Reload", function() if cur then navigate(cur.url, { nopush = true }) end end),
                b(marked and "Remove bookmark" or "Bookmark this page", function()
                    if not cur then return end
                    if marked then table.remove(bookmarks, marked)
                    else table.insert(bookmarks, { url = cur.url, title = cur.title }) end
                    save()
                    H.info(marked and "Bookmark removed." or "Bookmarked.", 2)
                end),
                b("Bookmarks (" .. #bookmarks .. ")", function() listScreen("Bookmarks", bookmarks, true) end),
                b("Recent pages", function() listScreen("Recent pages", recent, false) end),
                b("Exit", on_close),
            },
        }
        UIManager:show(dlg)
    end

    menu = H.menu{ title = "Gemini", items = {
        { text = "Menu...    (go to URL, bookmarks, history)", bold = true, callback = function() openMenu() end },
        { text = "Open start page", bold = true, callback = function() navigate(start) end },
        { text = "Exit", bold = true, callback = on_close },
    }, on_close = on_close, left_icon = "appbar.menu", on_left = function() openMenu() end,
        per_page = 8, font_size = 24, mandatory_font_size = 20, max_lines = 10 }
    UIManager:nextTick(function() navigate(start) end)
end)

return WidgetContainer:extend{ name = "kt_gemini", is_doc_only = false }
