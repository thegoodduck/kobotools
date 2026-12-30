-- Lite Web: a fast, paged, colour web browser for e-ink. Pages are fetched with LuaSocket,
-- cleaned (no JavaScript), and laid out by KOReader's built-in MuPDF HTML engine as pages
-- you turn like a book. Much lighter than Chromium: no extra process, ~no RAM, instant page turns.
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local START_LINKS = {
    { "Wikipedia", "https://en.m.wikipedia.org/wiki/Special:Random", "#2050D0" },
    { "Hacker News", "https://news.ycombinator.com/", "#F08010" },
    { "NPR Text", "https://text.npr.org/", "#E02020" },
    { "CNN Lite", "https://lite.cnn.com/", "#8030C0" },
    { "68k News", "http://68k.news/", "#20A030" },
    { "Legible News", "https://legiblenews.com/", "#009999" },
    { "Wiby (small web)", "https://wiby.me/surprise/", "#E04090" },
    { "Project Gutenberg", "https://www.gutenberg.org/ebooks/search/?sort_order=downloads", "#8B5020" },
    { "Lobsters", "https://lobste.rs/", "#A02020" },
    { "BBC News", "https://www.bbc.co.uk/news", "#102070" },
}

local function resolve(base, rel)
    if not rel or rel == "" then return base end
    rel = rel:gsub("^%s+", ""):gsub("%s+$", ""):gsub("&amp;", "&")
    if rel:find("^%a[%w+.-]*:") then return rel end
    local scheme, host = base:match("^(%a+)://([^/?#]+)")
    if not scheme then return rel end
    if rel:find("^//") then return scheme .. ":" .. rel end
    if rel:find("^/") then return scheme .. "://" .. host .. rel end
    if rel:find("^#") then return (base:gsub("#.*$", "")) .. rel end
    if rel:find("^%?") then return (base:gsub("[?#].*$", "")) .. rel end
    local dir = base:gsub("[?#].*$", ""):match("^(%a+://[^/]+/?.*/)") or (scheme .. "://" .. host .. "/")
    local path = dir .. rel
    -- normalise ./ and ../
    local pre, rest = path:match("^(%a+://[^/]+)(.*)$")
    local parts = {}
    for seg in rest:gmatch("[^/]*") do end
    for seg in (rest .. "/"):gmatch("([^/]*)/") do
        if seg == ".." then if #parts > 0 then table.remove(parts) end
        elseif seg ~= "." and seg ~= "" then parts[#parts + 1] = seg end
    end
    local out = pre .. "/" .. table.concat(parts, "/")
    if rest:sub(-1) == "/" and #parts > 0 then out = out .. "/" end
    return out
end

local function urldecode(s)
    return (s:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function latin1ToUtf8(s)
    local cp1252 = { [128] = 8364, [130] = 8218, [132] = 8222, [133] = 8230, [145] = 8216, [146] = 8217, [147] = 8220, [148] = 8221, [150] = 8211, [151] = 8212, [153] = 8482 }
    return (s:gsub("[\128-\255]", function(c)
        local b = c:byte()
        local cp = cp1252[b] or b
        if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
        return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    end))
end

local function attr(tag, name)
    return tag:match("[%s\"']" .. name .. "%s*=%s*\"([^\"]*)\"") or tag:match("[%s\"']" .. name .. "%s*=%s*'([^']*)'")
        or tag:match("[%s\"']" .. name .. "%s*=%s*([^%s>\"']+)")
end

-- case-insensitive tag pattern helper: "script" -> "[sS][cC]..."
local function ci(word)
    return (word:gsub("%a", function(c) return "[" .. c:lower() .. c:upper() .. "]" end))
end
local function dropBlocks(html, tags)
    for _, t in ipairs(tags) do
        local p = ci(t)
        html = html:gsub("<" .. p .. "[%s>].-</" .. p .. "%s*>", "")
        html = html:gsub("<" .. p .. "%s*/>", "")
    end
    return html
end

local BASE_CSS = [[
body { margin: 0.3em 0.5em; line-height: 1.35; color: #111; }
a { color: #1a44c8; text-decoration: underline; }
h1 { color: #b01010; font-size: 1.5em; } h2 { color: #1a44c8; font-size: 1.3em; } h3, h4 { color: #107030; }
img { max-width: 100%; height: auto; }
pre, code { font-family: monospace; font-size: 0.85em; white-space: pre-wrap; }
table { border-collapse: collapse; } td, th { border: 1px solid #999; padding: 0.15em 0.3em; }
th { background-color: #dde6ff; }
blockquote { margin-left: 0.8em; padding-left: 0.5em; border-left: 3px solid #f08010; }
.ktimg { color: #777; font-size: 0.8em; }
nav ul, header ul, footer ul { padding-left: 1em; }
]]

local VOID = { img = true, br = true, hr = true, input = true, meta = true, link = true, source = true, area = true, wbr = true, col = true, embed = true, param = true, track = true }
-- Remove whole elements (with their contents) whose opening tag matches pred(tagname, tagtext).
local function removeElements(html, pred)
    local out, pos = {}, 1
    while true do
        local s1, e1, name = html:find("<([%a][%w]*)[^>]*>", pos)
        if not s1 then break end
        local lname = name:lower()
        local tag = html:sub(s1, e1)
        if not VOID[lname] and tag:sub(-2) ~= "/>" and pred(lname, tag) then
            out[#out + 1] = html:sub(pos, s1 - 1)
            local depth, p2 = 1, e1 + 1
            while depth > 0 do
                local s2, e2, close, n2 = html:find("<(/?)([%a][%w]*)[^>]*>", p2)
                if not s2 then p2 = #html + 1 break end
                if n2:lower() == lname then
                    if close == "/" then depth = depth - 1 elseif html:sub(e2 - 1, e2) ~= "/>" then depth = depth + 1 end
                end
                p2 = e2 + 1
            end
            pos = p2
        else
            out[#out + 1] = html:sub(pos, e1)
            pos = e1 + 1
        end
    end
    out[#out + 1] = html:sub(pos)
    return table.concat(out)
end
local CLUTTER = { "navbox", "vector%-menu", "mw%-jump", "sidebar", "cookie", "consent", "banner", "advert", "promo", "popup", "modal", "share", "social", "newsletter", "subscribe", "related", "comments?%-", "breadcrumb", "skip%-link", "toc%-mobile", "noprint" }

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close, start_url)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local UIManager = require("ui/uimanager")
    local Device = require("device")
    local Screen = Device.screen
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local HtmlBoxWidget = require("ui/widget/htmlboxwidget")
    local lfs = require("libs/libkoreader-lfs")

    local st = K.settings("liteweb")
    local opts = {
        fsize = st:readSetting("fsize", 20),
        images = st:readSetting("images", 8),
        styles = st:readSetting("styles", false),
        reader = st:readSetting("reader", true),
        engine = st:readSetting("engine", "ddg"),
    }
    local bookmarks = st:readSetting("bookmarks") or {}
    local history = st:readSetting("history") or {}
    local function saveOpts()
        for k, v in pairs(opts) do st:saveSetting(k, v) end
        st:saveSetting("bookmarks", bookmarks)
        st:saveSetting("history", history)
        st:flush()
    end

    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local TOP = math.floor(96 * u)
    local STATUS = math.floor(52 * u)
    local BTN = math.floor(104 * u)
    local CH = H - TOP - STATUS - BTN - math.floor(16 * u)
    local ACC = K.C.purple

    local tmpdir = "/tmp/kt-liteweb"
    lfs.mkdir(tmpdir)

    local cur = { url = nil, title = "Lite Web", html = nil, css = nil, page = 1 }
    local back, fwd = {}, {}
    local root, topbar, statusbar, box
    local loadUrl, showHtml

    local function setStatus()
        local host = cur.url and (cur.url:match("^%a+://([^/]+)") or cur.url) or "start page"
        local pages = box and box.page_count or 1
        statusbar.text = string.format("%s   ·   page %d / %d", host, box and box.page_number or 1, math.max(1, pages))
    end

    local function refresh(full)
        setStatus()
        UIManager:setDirty(root, full and "full" or "ui")
    end

    local function gotoPage(p)
        if not box or not box.document then return end
        p = K.clamp(p, 1, math.max(1, box.page_count))
        if p == box.page_number then return end
        box:freeBb()
        box:setPageNumber(p)
        cur.page = p
        refresh(p % 6 == 0)
    end

    -- ------------------------------------------------------------ page cleaning
    local function clean(html, base)
        local meta_cs = html:sub(1, 3000):match("[cC][hH][aA][rR][sS][eE][tT]%s*=%s*[\"']?([%w%-_]+)")
        if meta_cs and (meta_cs:lower():find("8859") or meta_cs:lower():find("1252") or meta_cs:lower() == "latin1") then
            html = latin1ToUtf8(html)
        end
        html = html:gsub("<!%-%-.-%-%->", "")
        local title = html:match("<[tT][iI][tT][lL][eE][^>]*>(.-)</[tT][iI][tT][lL][eE]>")
        title = title and K.strip(title) or nil
        local bhref = html:match("<[bB][aA][sS][eE]%s[^>]-href%s*=%s*[\"']([^\"']+)")
        if bhref then base = resolve(base, bhref) end
        local css = {}
        if opts.styles then
            for s in html:gmatch("<[sS][tT][yY][lL][eE][^>]*>(.-)</[sS][tT][yY][lL][eE]>") do
                s = s:gsub("@import[^;]*;", ""):gsub("@font%-face%s*%b{}", "")
                css[#css + 1] = s
            end
        end
        local body = html:match("<[bB][oO][dD][yY][^>]*>(.*)</[bB][oO][dD][yY]>") or html:match("<[bB][oO][dD][yY][^>]*>(.*)$") or html
        body = dropBlocks(body, { "script", "style", "noscript", "svg", "iframe", "object", "video", "audio", "canvas", "template", "select", "button", "picture" })
        body = body:gsub("<[sS][oO][uU][rR][cC][eE][^>]*>", ""):gsub("<[lL][iI][nN][kK][^>]*>", ""):gsub("<[mM][eE][tT][aA][^>]*>", "")
        body = body:gsub("<[iI][nN][pP][uU][tT][^>]*>", function(tag)
            local ty = (attr(tag, "type") or "text"):lower()
            if ty == "hidden" or ty == "checkbox" or ty == "radio" then return "" end
            if ty == "submit" then return " [" .. (attr(tag, "value") or "Submit") .. "] " end
            return " [▭ " .. (attr(tag, "placeholder") or attr(tag, "name") or "field") .. "] "
        end)
        body = body:gsub("<[tT][eE][xX][tT][aA][rR][eE][aA].-</[tT][eE][xX][tT][aA][rR][eE][aA]>", " [text box] ")
        if opts.reader then
            local main = body:match("<[aA][rR][tT][iI][cC][lL][eE][^>]*>(.*)</[aA][rR][tT][iI][cC][lL][eE]>")
                or body:match("<[mM][aA][iI][nN][^>]*>(.*)</[mM][aA][iI][nN]>")
            if main and #main > 500 then body = main end
            body = dropBlocks(body, { "nav", "header", "footer", "aside", "form" })
        end
        local okr, cleaned = pcall(removeElements, body, function(name, tag)
            local low = tag:lower()
            if low:find("%shidden[%s>=/]") or low:find("aria%-hidden%s*=%s*[\"']?true") or low:find("display%s*:%s*none") then return true end
            if opts.reader then
                local cls = (low:match("class%s*=%s*\"([^\"]*)\"") or "") .. " " .. (low:match("id%s*=%s*\"([^\"]*)\"") or "")
                for _, c in ipairs(CLUTTER) do if cls:find(c) then return true end end
            end
            return false
        end)
        if okr and #cleaned > 200 then body = cleaned end
        if not opts.styles then
            body = body:gsub("(<[%a][^>]-)%s+style%s*=%s*\"[^\"]*\"", "%1"):gsub("(<[%a][^>]-)%s+style%s*=%s*'[^']*'", "%1")
            body = body:gsub("(<[%a][^>]-)%s+class%s*=%s*\"[^\"]*\"", "%1")
        end
        -- absolute links
        body = body:gsub("(<[aA]%s[^>]-[hH][rR][eE][fF]%s*=%s*)([\"'])(.-)%2", function(pre, q, href)
            if href:find("^#") then return pre .. q .. href .. q end
            if href:find("^javascript:") then return pre .. q .. "#" .. q end
            return pre .. q .. resolve(base, href):gsub("%%", "%%%%"):gsub("%%%%", "%%") .. q
        end)
        -- images
        local imgs = {}
        body = body:gsub("<[iI][mM][gG]%s[^>]*>", function(tag)
            local src = attr(tag, "data%-src") or attr(tag, "data%-lazy%-src") or attr(tag, "src")
            if src and src:find("^data:") then src = attr(tag, "data%-src") end
            local alt = attr(tag, "alt") or ""
            if src and src ~= "" and #imgs < opts.images then
                local w = tonumber(attr(tag, "width") or "")
                if w and w < 8 then return "" end -- tracking pixels
                imgs[#imgs + 1] = resolve(base, src)
                return string.format('<img src="i%d.img" alt="%s"/>', #imgs, alt:gsub("[\"<>]", ""))
            end
            if alt ~= "" then return '<span class="ktimg">[' .. alt:gsub("[<>]", "") .. ']</span>' end
            return ""
        end)
        -- layout tables (a table inside a table) don't paginate: flatten them into blocks
        local depth, nested = 0, false
        for close in body:gmatch("<(/?)[tT][aA][bB][lL][eE][%s>]") do
            depth = depth + (close == "/" and -1 or 1)
            if depth >= 2 then nested = true break end
        end
        if nested then
            body = body:gsub("<[tT][aA][bB][lL][eE][^>]*>", "<div>"):gsub("</[tT][aA][bB][lL][eE]%s*>", "</div>"):gsub("</?[tT][bB][oO][dD][yY][^>]*>", "")
            body = body:gsub("<[tT][rR][^>]*>", "<div>"):gsub("</[tT][rR]%s*>", "</div>")
            body = body:gsub("<[tT][dD]([^>]*)>", "<span%1> "):gsub("</[tT][dD]%s*>", " </span>")
            body = body:gsub("<[tT][hH]([^>]*)>", "<b%1> "):gsub("</[tT][hH]%s*>", " </b>")
        end
        if opts.reader and title and not body:find("<[hH]1") then body = "<h1>" .. title:gsub("[<>]", "") .. "</h1>" .. body end
        if #body > 1500000 then body = body:sub(1, 1500000) end
        return body, title, table.concat(css, "\n"), imgs, base
    end

    local function clearTmp()
        for f in lfs.dir(tmpdir) do if f:find("^i%d+%.") then os.remove(tmpdir .. "/" .. f) end end
    end
    local exts = {}
    local function fetchImages(imgs)
        clearTmp()
        exts = {}
        local ok_n = 0
        for i, src in ipairs(imgs) do
            local data = K.fetch(src, nil, 900000)
            if data then
                local head = data:sub(1, 16)
                local good = head:find("^\137PNG") or head:find("^\255\216") or head:find("^GIF8") or head:find("^BM")
                    or (data:sub(1, 600):find("<svg") ~= nil)
                local ext = head:find("^\137PNG") and "png" or head:find("^\255\216") and "jpg" or head:find("^GIF8") and "gif" or head:find("^BM") and "bmp" or "svg"
                if good then
                    local f = io.open(tmpdir .. "/i" .. i .. "." .. ext, "wb")
                    if f then f:write(data); f:close(); ok_n = ok_n + 1; exts[i] = ext end
                end
            end
        end
        return ok_n
    end

    local function startPage()
        local h = { "<h1>Lite Web</h1><p>Fast paged browsing. Tap a link; swipe or use ▲▼ to turn pages.</p>" }
        h[#h + 1] = '<table width="100%">'
        for i, l in ipairs(START_LINKS) do
            if i % 2 == 1 then h[#h + 1] = "<tr>" end
            h[#h + 1] = string.format('<td style="background-color:%s; padding:0.6em; border:3px solid white"><a style="color:white; font-weight:bold; text-decoration:none" href="%s">%s</a></td>', l[3], l[2], l[1])
            if i % 2 == 0 then h[#h + 1] = "</tr>" end
        end
        h[#h + 1] = "</table>"
        if #bookmarks > 0 then
            h[#h + 1] = "<h2>Bookmarks</h2><ul>"
            for _, b in ipairs(bookmarks) do h[#h + 1] = string.format('<li><a href="%s">%s</a></li>', b.url, b.title) end
            h[#h + 1] = "</ul>"
        end
        if #history > 0 then
            h[#h + 1] = "<h2>Recent</h2><ul>"
            for i = #history, math.max(1, #history - 9), -1 do
                h[#h + 1] = string.format('<li><a href="%s">%s</a></li>', history[i].url, history[i].title)
            end
            h[#h + 1] = "</ul>"
        end
        return table.concat(h)
    end

    -- ------------------------------------------------------------ rendering
    showHtml = function(body, css, page, use_res)
        if box then box:free() end
        box = HtmlBoxWidget:new{ dimen = Geom:new{ w = W, h = CH }, dialog = root }
        box.html_link_tapped_callback = function(link)
            if link.uri then
                local u2 = link.uri
                local dd = u2:match("duckduckgo%.com/l/%?.-uddg=([^&]+)")
                if dd then u2 = urldecode(dd) end
                if u2:find("^#") then return end
                loadUrl(u2)
            elseif link.page then
                gotoPage(link.page + 1)
            end
        end
        local ok, err = pcall(function()
            box:setContent(body, BASE_CSS .. (css or ""), Screen:scaleBySize(opts.fsize), false, false, use_res and tmpdir or nil)
        end)
        if not ok then
            K.info("Could not lay out this page:\n" .. tostring(err))
            box:setContent("<p>Layout failed.</p>", BASE_CSS, Screen:scaleBySize(opts.fsize))
        end
        if page and page > 1 and page <= box.page_count then box:setPageNumber(page) end
        root.content[1] = box
        refresh(true)
    end

    local function pushHistory()
        if cur.url then
            back[#back + 1] = { url = cur.url, page = box and box.page_number or 1 }
            if #back > 40 then table.remove(back, 1) end
        end
    end

    local function addHistory(url, title)
        for i = #history, 1, -1 do if history[i].url == url then table.remove(history, i) end end
        history[#history + 1] = { url = url, title = (title or url):sub(1, 80) }
        while #history > 60 do table.remove(history, 1) end
        saveOpts()
    end

    local function render(url, page, no_push)
        if not no_push then pushHistory(); fwd = {} end
        K.work("Loading " .. (url:match("^%a+://([^/]+)") or url) .. "…", function()
            local data, final, headers = K.fetch(url, { ["Accept"] = "text/html,application/xhtml+xml,text/plain;q=0.9,image/*;q=0.8" }, 4000000)
            if not data then return nil, final end
            local ctype = headers and (headers["content-type"] or "") or ""
            local head = data:sub(1, 16)
            if ctype:find("^image/") or head:find("^\137PNG") or head:find("^\255\216") or head:find("^GIF8") then
                clearTmp()
                local ext = head:find("^\137PNG") and "png" or head:find("^GIF8") and "gif" or "jpg"
                local f = io.open(tmpdir .. "/i1." .. ext, "wb"); f:write(data); f:close()
                return { body = '<img src="i1.' .. ext .. '"/>', title = final:match("[^/]+$") or "image", url = final, res = true }
            end
            if ctype:find("^text/plain") or ctype:find("gemini") then
                local esc = data:gsub("&", "&amp;"):gsub("<", "&lt;")
                return { body = "<pre>" .. esc .. "</pre>", title = final, url = final }
            end
            if not (ctype == "" or ctype:find("html") or ctype:find("xml")) then
                return nil, "Can't show " .. ctype .. " here"
            end
            local body, title, css, imgs, base = clean(data, final)
            local n = 0
            if #imgs > 0 then n = fetchImages(imgs) end
            body = body:gsub('<img src="i(%d+)%.img"', function(i)
                local e = exts[tonumber(i)]
                return e and ('<img src="i' .. i .. '.' .. e .. '"') or '<img src="missing.png"'
            end)
            return { body = body, title = title or final, css = css, url = final, res = n > 0, base = base, raw = data }
        end, function(res, err)
            if not res then
                if not no_push and #back > 0 then table.remove(back) end
                K.info("Could not open page:\n" .. tostring(err), 6)
                return
            end
            cur = { url = res.url, title = res.title, body = res.body, css = res.css, res = res.res, raw = res.raw, base = res.base }
            addHistory(res.url, res.title)
            showHtml(res.body, res.css, page, res.res)
        end)
    end

    loadUrl = function(url, page, no_push)
        url = url:gsub("^%s+", ""):gsub("%s+$", "")
        if url == "" then return end
        if url == "about:start" then
            pushHistory()
            cur = { url = nil, title = "Lite Web" }
            showHtml(startPage(), nil, 1)
            return
        end
        if not url:find("^%a+://") then
            if url:find("^[%w%-]+%.[%w%.%-]+[/%w]*") and not url:find("%s") then url = "https://" .. url
            else
                local q = K.urlencode(url)
                if opts.engine == "wiby" then url = "https://wiby.me/?q=" .. q
                elseif opts.engine == "frog" then url = "http://frogfind.com/?q=" .. q
                elseif opts.engine == "wiki" then url = "https://en.m.wikipedia.org/w/index.php?search=" .. q
                else url = "https://html.duckduckgo.com/html/?q=" .. q end
            end
        end
        if not url:find("^https?://") then K.info("Only http(s) links are supported:\n" .. url) return end
        render(url, page, no_push)
    end

    local function goBack()
        if #back == 0 then K.info("No previous page", 2) return end
        local b = table.remove(back)
        if cur.url then fwd[#fwd + 1] = { url = cur.url, page = box and box.page_number or 1 } end
        render(b.url, b.page, true)
    end
    local function goFwd()
        if #fwd == 0 then return end
        local f = table.remove(fwd)
        pushHistory()
        render(f.url, f.page, true)
    end

    -- GET forms: let the user fill the first text field
    local function forms()
        if not cur.raw then K.info("No forms on this page.") return end
        local list = {}
        for ftag, inner in cur.raw:gmatch("(<[fF][oO][rR][mM][^>]*>)(.-)</[fF][oO][rR][mM]>") do
            local method = (attr(ftag, "method") or "get"):lower()
            if method == "get" then
                local fields, textname = {}, nil
                for itag in inner:gmatch("<[iI][nN][pP][uU][tT][^>]*>") do
                    local ty = (attr(itag, "type") or "text"):lower()
                    local name = attr(itag, "name")
                    if name then
                        if (ty == "text" or ty == "search") and not textname then textname = name
                        elseif ty == "hidden" then fields[#fields + 1] = { name, attr(itag, "value") or "" } end
                    end
                end
                if textname then
                    list[#list + 1] = { action = resolve(cur.base or cur.url, attr(ftag, "action") or cur.url), fields = fields, text = textname }
                end
            end
        end
        if #list == 0 then K.info("No fillable search/GET forms on this page.") return end
        local names = {}
        for i, f in ipairs(list) do names[i] = (f.action:match("^%a+://[^/]+(/[^?]*)") or f.action) .. "  (" .. f.text .. ")" end
        K.choose("Fill a form", names, function(i)
            local f = list[i]
            K.input("Enter " .. f.text, "", function(t)
                local q = { K.urlencode(f.text) .. "=" .. K.urlencode(t) }
                for _, kv in ipairs(f.fields) do q[#q + 1] = K.urlencode(kv[1]) .. "=" .. K.urlencode(kv[2]) end
                loadUrl(f.action:gsub("%?.*$", "") .. "?" .. table.concat(q, "&"))
            end)
        end)
    end

    local function bookmarksMenu()
        local items = {}
        local m
        for i, b in ipairs(bookmarks) do
            items[#items + 1] = { text = b.title, mandatory = b.url:match("^%a+://([^/]+)"), callback = function()
                K.close(m); loadUrl(b.url)
            end, hold_callback = function()
                K.confirm("Delete bookmark?\n" .. b.title, function()
                    table.remove(bookmarks, i); saveOpts(); K.close(m)
                end, "Delete")
            end }
        end
        if #items == 0 then items[1] = { text = "No bookmarks yet — use ☰ › Add bookmark" } end
        m = K.menu{ title = "Bookmarks (hold to delete)", items = items }
    end

    local function historyMenu()
        local items = {}
        local m
        for i = #history, 1, -1 do
            local h = history[i]
            items[#items + 1] = { text = h.title, mandatory = h.url:match("^%a+://([^/]+)"), callback = function() K.close(m); loadUrl(h.url) end }
        end
        if #items == 0 then items[1] = { text = "No history" } end
        m = K.menu{ title = "History", items = items }
    end

    local function rerender()
        if cur.body then showHtml(cur.body, cur.css, 1, cur.res)
        elseif not cur.url then showHtml(startPage(), nil, 1) end
    end

    local function menu()
        local opt = {
            "Search the web…", "Add bookmark", "Bookmarks", "History", "Forward ▶",
            "Text larger (A+)", "Text smaller (A−)",
            "Images: " .. (opts.images == 0 and "off" or (opts.images .. " per page")),
            "Reader mode: " .. (opts.reader and "on" or "off"),
            "Page styles: " .. (opts.styles and "on" or "off"),
            "Simplify page (FrogFind)", "Fill a search form…", "Go to page…",
            "Search engine: " .. opts.engine, "Reload", "Clear history", "Save page for offline", "Saved pages",
            "Links on this page…", "Find in page…",
        }
        -- show the most-used entries first; map the display order back to the handler numbers
        local order = { 1, 19, 20, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
        local shown = {}
        for k, idx in ipairs(order) do shown[k] = opt[idx] end
        K.choose("Lite Web", shown, function(di)
            local i = order[di]
            if i == 1 then K.input("Search", "words or address", function(t) loadUrl(t) end)
            elseif i == 2 then
                if not cur.url then K.info("Start page can't be bookmarked") return end
                bookmarks[#bookmarks + 1] = { url = cur.url, title = (cur.title or cur.url):sub(1, 80) }
                saveOpts(); K.info("Bookmarked", 2)
            elseif i == 3 then bookmarksMenu()
            elseif i == 4 then historyMenu()
            elseif i == 5 then goFwd()
            elseif i == 6 then opts.fsize = math.min(40, opts.fsize + 2); saveOpts(); rerender()
            elseif i == 7 then opts.fsize = math.max(12, opts.fsize - 2); saveOpts(); rerender()
            elseif i == 8 then
                opts.images = opts.images == 0 and 8 or (opts.images == 8 and 24 or 0); saveOpts()
                K.info("Images: " .. (opts.images == 0 and "off" or opts.images) .. " (applies on next load)", 2)
            elseif i == 9 then opts.reader = not opts.reader; saveOpts(); if cur.url then loadUrl(cur.url, 1, true) end
            elseif i == 10 then opts.styles = not opts.styles; saveOpts(); if cur.url then loadUrl(cur.url, 1, true) end
            elseif i == 11 then if cur.url then loadUrl("http://frogfind.com/read.php?a=" .. K.urlencode(cur.url)) end
            elseif i == 12 then forms()
            elseif i == 13 then
                K.input("Go to page (1–" .. (box and box.page_count or 1) .. ")", "", function(t)
                    local p = typed(t, "Go to page", true); if p then gotoPage(p) end
                end, nil, true)
            elseif i == 14 then
                local engines = { "ddg", "wiki", "wiby", "frog" }
                K.choose("Search engine", { "DuckDuckGo", "Wikipedia", "Wiby (small web)", "FrogFind (simplified)" }, function(j)
                    opts.engine = engines[j]; saveOpts()
                end)
            elseif i == 15 then if cur.url then loadUrl(cur.url, box and box.page_number or 1, true) else rerender() end
            elseif i == 16 then history = {}; saveOpts(); K.info("History cleared", 2)
            elseif i == 17 then
                if not cur.body then K.info("Nothing to save on this page") return end
                local saved = st:readSetting("saved") or {}
                saved[#saved + 1] = { title = (cur.title or cur.url or "page"):sub(1, 80), url = cur.url, body = cur.body, date = os.date("%Y-%m-%d") }
                while #saved > 40 do table.remove(saved, 1) end
                st:saveSetting("saved", saved); st:flush()
                K.info("Saved for offline reading (text only)", 2)
            elseif i == 19 then
                -- every link as a big tappable list: much easier than hitting tiny links on e-ink
                if not cur.body then K.info("No page loaded") return end
                local items, lm, seen = {}, nil, {}
                for href, label in cur.body:gmatch('<a[^>]-href="([^"]+)"[^>]*>(.-)</a>') do
                    label = K.strip(label):gsub("%s+", " "):gsub("^%s+", "")
                    if href:find("^https?://") and not seen[href] and label ~= "" then
                        seen[href] = true
                        items[#items + 1] = { text = label:sub(1, 90), mandatory = (href:match("^https?://([^/]+)") or ""):sub(1, 24), callback = function() K.close(lm); loadUrl(href) end }
                    end
                end
                if #items == 0 then K.info("No links on this page") return end
                lm = K.menu{ title = #items .. " links", items = items }
            elseif i == 20 then
                if not cur.body then K.info("No page loaded") return end
                K.input("Find in page", "", function(q)
                    if q == "" then return end
                    local text = K.strip(cur.body):gsub("%s+", " ")
                    local lower, ql = text:lower(), q:lower()
                    local hits, pos = {}, 1
                    while #hits < 30 do
                        local a = lower:find(ql, pos, true)
                        if not a then break end
                        hits[#hits + 1] = "…" .. text:sub(math.max(1, a - 80), a - 1) .. "[" .. text:sub(a, a + #q - 1) .. "]" .. text:sub(a + #q, a + #q + 80) .. "…"
                        pos = a + #q
                    end
                    K.viewer(#hits .. " matches for \"" .. q .. "\"", #hits > 0 and table.concat(hits, "\n\n") or "Not found on this page.", { font_size = 24 })
                end)
            elseif i == 18 then
                local saved = st:readSetting("saved") or {}
                local items, sm = {}, nil
                for k = #saved, 1, -1 do
                    local sp = saved[k]
                    items[#items + 1] = { text = sp.title, mandatory = sp.date, callback = function()
                        K.close(sm)
                        pushHistory()
                        cur = { url = sp.url, title = sp.title, body = sp.body }
                        showHtml(sp.body, nil, 1, false)
                    end, hold_callback = function() K.confirm("Delete saved page?", function() table.remove(saved, k); st:saveSetting("saved", saved); st:flush(); K.close(sm) end) end }
                end
                if #items == 0 then items[1] = { text = "No saved pages yet — use ☰ › Save page for offline" } end
                sm = K.menu{ title = "Saved pages (hold = delete)", items = items }
            end
        end)
    end

    -- ------------------------------------------------------------ layout
    local function exit()
        UIManager:close(root)
        on_close()
    end
    topbar = K.board(W, TOP, function(_, bb, x, y)
        K.fill(bb, x, y, W, TOP, ACC)
        local s = math.floor(TOP * 0.74)
        local m = math.floor((TOP - s) / 2)
        K.rrect(bb, x + m, y + m, s, s, K.WHITE, math.floor(s / 5))
        K.drawText(bb, "⌂", math.floor(52 * u), x + m, y + m, s, s, ACC, true)
        K.rrect(bb, x + W - s - m, y + m, s, s, K.WHITE, math.floor(s / 5))
        K.drawText(bb, "✕", math.floor(50 * u), x + W - s - m, y + m, s, s, ACC, true)
        local ux = x + s + 2 * m
        local uw = W - 2 * (s + 2 * m)
        K.rrect(bb, ux, y + m, uw, s, K.WHITE, math.floor(s / 4))
        local label = cur.url and (cur.title ~= "" and cur.title or cur.url) or "Search or type address"
        local tw = K.ColorText:new{ text = label, face = require("ui/font"):getFace("cfont", K.fs(32 * u)), max_width = uw - 30, fgcolor = cur.url and K.BLACK or K.DARK }
        tw:paintTo(bb, ux + 15, y + m + math.floor((s - tw:getSize().h) / 2))
        tw:free()
    end, function(_, tx)
        if tx < TOP then loadUrl("about:start")
        elseif tx > W - TOP then exit()
        else K.input("Address or search", "e.g. wikipedia.org or kobo e-reader", function(t) loadUrl(t) end, cur.url or "") end
    end)

    statusbar = { text = "" }
    local statusw = K.board(W, STATUS, function(_, bb, x, y)
        K.fill(bb, x, y, W, STATUS, K.C.lpurple)
        K.drawText(bb, statusbar.text, math.floor(28 * u), x, y, W, STATUS, K.C.navy, true)
    end)

    local btns = K.row({
        { text = "◀ Back", callback = goBack },
        { text = "▲ Prev", callback = function() if box then gotoPage(box.page_number - 1) end end },
        { text = "▼ Next", bg = K.C.lpurple, callback = function() if box then gotoPage(box.page_number + 1) end end },
        { text = "★ Marks", callback = bookmarksMenu },
        { text = "☰ Menu", callback = menu },
    }, W - math.floor(20 * u), BTN, math.floor(8 * u), 30)

    local content = FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, width = W, height = CH, background = K.WHITE,
        HtmlBoxWidget:new{ dimen = Geom:new{ w = W, h = CH } } }
    root = InputContainer:new{
        name = "kt_liteweb", covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = W, h = H },
        FrameContainer:new{ background = K.WHITE, bordersize = 0, padding = 0, margin = 0, width = W, height = H,
            VerticalGroup:new{ align = "left",
                topbar, content, statusw,
                require("ui/widget/verticalspan"):new{ width = math.floor(8 * u) },
                HorizontalGroup:new{ HorizontalSpan:new{ width = math.floor(10 * u) }, btns },
            } },
    }
    root.content = content
    local carea = Geom:new{ x = 0, y = TOP, w = W, h = CH }
    root.ges_events = {
        WebSwipe = { GestureRange:new{ ges = "swipe", range = carea } },
        WebTap = { GestureRange:new{ ges = "tap", range = carea } },
    }
    function root:onWebSwipe(_, ges)
        if not box then return true end
        local d = ges.direction
        if d == "west" or d == "north" then gotoPage(box.page_number + 1)
        elseif d == "east" or d == "south" then gotoPage(box.page_number - 1) end
        return true
    end
    function root:onWebTap(_, ges)
        -- non-link tap: left third = previous page, rest = next page
        if not box then return true end
        if ges.pos.x < W / 3 then gotoPage(box.page_number - 1) else gotoPage(box.page_number + 1) end
        return true
    end
    root.key_events = { Close = { { "Back" } }, PgFwd = { { "RPgFwd" } }, PgBack = { { "RPgBack" } } }
    function root:onClose() exit() return true end
    function root:onPgFwd() if box then gotoPage(box.page_number + 1) end return true end
    function root:onPgBack() if box then gotoPage(box.page_number - 1) end return true end
    function root:onCloseWidget() if box then box:free() end end

    UIManager:show(root)
    showHtml(startPage(), nil, 1)
    if start_url and start_url ~= "" then loadUrl(start_url) end
end

return __kt_app
