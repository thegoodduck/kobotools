-- Minimal readable-content extractor: HTML string -> title, clean HTML body.
local X = {}

local VOID = { br = 1, img = 1, hr = 1, input = 1, meta = 1, link = 1, area = 1, base = 1, col = 1,
    embed = 1, source = 1, track = 1, wbr = 1, param = 1 }
local RAW = { script = 1, style = 1, textarea = 1, noscript = 1, template = 1 }
local SKIP = { script = 1, style = 1, noscript = 1, svg = 1, template = 1, iframe = 1, nav = 1, aside = 1,
    footer = 1, form = 1, button = 1, select = 1, textarea = 1, input = 1, head = 1, canvas = 1, object = 1,
    embed = 1, audio = 1, video = 1, dialog = 1, menu = 1, math = 1 }
local INLINE = { a = 1, span = 1, b = 1, strong = 1, i = 1, em = 1, u = 1, small = 1, sup = 1, sub = 1,
    code = 1, mark = 1, abbr = 1, cite = 1, time = 1, font = 1, label = 1, s = 1, del = 1, ins = 1, q = 1,
    img = 1, wbr = 1, big = 1, kbd = 1, var = 1, samp = 1, bdi = 1, bdo = 1, data = 1, dfn = 1, picture = 1 }
local HEAD = { h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1 }
local LEAF = { p = 1, pre = 1, figcaption = 1, dt = 1, dd = 1, h1 = 1, h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1 }
local BLOCKCHILD = { p = 1, ul = 1, ol = 1, div = 1, blockquote = 1, pre = 1, table = 1, section = 1, h1 = 1,
    h2 = 1, h3 = 1, h4 = 1, h5 = 1, h6 = 1 }
local JUNK = { "comment", "sidebar", "footer", "masthead", "menu", "navbar", "promo", "advert", "cookie",
    "newsletter", "subscribe", "social", "share", "related", "breadcrumb", "popup", "modal", "banner" }

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", mdash = "\u{2014}",
    ndash = "\u{2013}", hellip = "\u{2026}", lsquo = "\u{2018}", rsquo = "\u{2019}", ldquo = "\u{201C}",
    rdquo = "\u{201D}", copy = "\u{A9}", reg = "\u{AE}", trade = "\u{2122}", bull = "\u{2022}",
    middot = "\u{B7}", laquo = "\u{AB}", raquo = "\u{BB}", euro = "\u{20AC}", pound = "\u{A3}",
    deg = "\u{B0}", times = "\u{D7}", eacute = "\u{E9}", egrave = "\u{E8}", agrave = "\u{E0}",
    ccedil = "\u{E7}", uuml = "\u{FC}", ouml = "\u{F6}", auml = "\u{E4}", szlig = "\u{DF}" }

local function utf8char(n)
    if n < 1 or n > 0x10FFFF or (n >= 0xD800 and n < 0xE000) then return "" end
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    if n < 0x10000 then
        return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
    end
    return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
        0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end

function X.decode(s)
    if not s:find("&", 1, true) then return s end
    s = s:gsub("&#[xX](%x+);", function(h) return utf8char(tonumber(h, 16) or 0) end)
    s = s:gsub("&#(%d+);", function(d) return utf8char(tonumber(d) or 0) end)
    s = s:gsub("&(%a+);", function(n) return ENT[n] or ENT[n:lower()] or ("&" .. n .. ";") end)
    return s
end

function X.escape(s)
    return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

-- latin1 / cp1252-ish bytes -> UTF-8
function X.latin1ToUtf8(s)
    return (s:gsub("[\128-\255]", function(c) return utf8char(c:byte()) end))
end

local function attr(attrs, name)
    local v = attrs:match("[%s\"']" .. name .. "%s*=%s*\"([^\"]*)\"")
        or attrs:match("[%s\"']" .. name .. "%s*=%s*'([^']*)'")
        or attrs:match("[%s\"']" .. name .. "%s*=%s*([^%s\"'>]+)")
    return v
end
X.attr = attr

-- Tokenise into a light tree. node = { tag=, parent=, kids={}, class=, id= }
function X.parse(html)
    local root = { tag = "#root", kids = {}, class = "", id = "" }
    local cur = root
    local pos, n = 1, #html
    local meta = {}
    local count = 0
    while pos <= n do
        local lt = html:find("<", pos, true)
        if not lt then
            cur.kids[#cur.kids + 1] = html:sub(pos)
            break
        end
        if lt > pos then cur.kids[#cur.kids + 1] = html:sub(pos, lt - 1) end
        if html:sub(lt, lt + 3) == "<!--" then
            local e = html:find("-->", lt + 4, true)
            pos = e and e + 3 or n + 1
        elseif html:find("^<[!?]", lt) then
            local e = html:find(">", lt + 2, true)
            pos = e and e + 1 or n + 1
        else
            local closing, name = html:match("^<(/?)([%a][%w:%-]*)", lt)
            if not name then
                cur.kids[#cur.kids + 1] = "<"
                pos = lt + 1
            else
                name = name:lower()
                -- find end of tag honouring quotes
                local p = lt + 1 + #closing + #name
                local q = p
                while true do
                    local e = html:find("[>\"']", q)
                    if not e then q = n + 1 break end
                    local ch = html:sub(e, e)
                    if ch == ">" then q = e break end
                    local close = html:find(ch, e + 1, true)
                    if not close then q = n + 1 break end
                    q = close + 1
                end
                local attrs = " " .. html:sub(p, q - 1)
                pos = q + 1
                if closing == "/" then
                    -- pop to the matching ancestor, if any
                    local a = cur
                    while a and a.tag ~= name do a = a.parent end
                    if a and a.parent then cur = a.parent end
                else
                    if name == "meta" then
                        local k = attr(attrs, "property") or attr(attrs, "name") or attr(attrs, "http%-equiv")
                        local v = attr(attrs, "content")
                        if k and v then meta[k:lower()] = X.decode(v) end
                        local cs = attr(attrs, "charset")
                        if cs then meta.charset = cs:lower() end
                    end
                    if RAW[name] then
                        local s, e = html:find("</" .. name, pos, true)
                        -- case-insensitive fallback for uppercase closers
                        if not s then s, e = html:lower():find("</" .. name, pos, true) end
                        if name == "textarea" or name == "noscript" or name == "template" then
                            -- skip content entirely
                        end
                        local e2 = s and html:find(">", e, true)
                        pos = e2 and e2 + 1 or n + 1
                    else
                        -- implied end tags
                        if name == "p" or name == "li" or name == "dt" or name == "dd" or name == "tr"
                            or name == "td" or name == "th" or name == "option" then
                            local a = cur
                            while a and a.tag ~= "#root" do
                                if a.tag == name then cur = a.parent break end
                                if a.tag == "ul" or a.tag == "ol" or a.tag == "table" or a.tag == "div"
                                    or a.tag == "dl" or a.tag == "body" then break end
                                a = a.parent
                            end
                        elseif HEAD[name] or name == "ul" or name == "ol" or name == "div" or name == "table"
                            or name == "blockquote" or name == "section" or name == "article" then
                            if cur.tag == "p" then cur = cur.parent end
                        end
                        local node = { tag = name, parent = cur, kids = {},
                            class = (attr(attrs, "class") or ""):lower(), id = (attr(attrs, "id") or ""):lower() }
                        cur.kids[#cur.kids + 1] = node
                        count = count + 1
                        if not VOID[name] and not attrs:find("/%s*$") then cur = node end
                    end
                end
            end
        end
    end
    return root, meta
end

local function isJunk(node)
    local s = node.class .. " " .. node.id
    if s == " " then return false end
    for _, j in ipairs(JUNK) do
        if s:find(j, 1, true) then return true end
    end
    return false
end

local function textOf(node, out)
    out = out or {}
    for _, k in ipairs(node.kids) do
        if type(k) == "string" then
            out[#out + 1] = k
        elseif not SKIP[k.tag] then
            if k.tag == "br" then out[#out + 1] = " " else textOf(k, out) end
        end
    end
    return out
end

local function clean(s)
    s = X.decode(s)
    s = s:gsub("[%s\194\160]+", " ")
    return (s:gsub("^ ", ""):gsub(" $", ""))
end

local function plain(node)
    return clean(table.concat(textOf(node)))
end

-- choose best content container
local function pickBest(root)
    local best, best_score = nil, 0
    local function visit(node)
        local own = 0
        for _, k in ipairs(node.kids) do
            if type(k) == "table" and not SKIP[k.tag] then
                visit(k)
                if k.tag == "p" or k.tag == "pre" then
                    local len = #plain(k)
                    if len >= 25 then own = own + len + 10 end
                elseif k.tag == "li" then
                    local len = #plain(k)
                    if len >= 60 then own = own + len * 0.4 end
                end
            elseif type(k) == "string" and (node.tag == "div" or node.tag == "article" or node.tag == "section"
                or node.tag == "main" or node.tag == "td") then
                -- raw text directly inside containers (pages without <p>)
                local len = #clean(k)
                if len >= 80 then own = own + len * 0.7 end
            end
        end
        node.own_score = own
        if own > 0 then
            -- paragraphs also count (with decay) for the next few ancestors, so a container
            -- holding several sections beats any single section
            local p, f = node.parent, 0.5
            while p and f > 0.2 do
                p.sub_score = (p.sub_score or 0) + own * f
                p = p.parent
                f = f * 0.66
            end
        end
    end
    visit(root)
    local function pick(node)
        local sc = (node.own_score or 0) + (node.sub_score or 0)
        if node.tag == "article" or node.tag == "main" then sc = sc * 1.3 end
        if node.class:find("article") or node.class:find("content") or node.class:find("post")
            or node.id:find("content") or node.id:find("article") then sc = sc * 1.1 end
        if isJunk(node) then sc = sc * 0.3 end
        if sc > best_score then best, best_score = node, sc end
        for _, k in ipairs(node.kids) do
            if type(k) == "table" and not SKIP[k.tag] then pick(k) end
        end
    end
    pick(root)
    return best
end

local function findTag(node, tag)
    for _, k in ipairs(node.kids) do
        if type(k) == "table" then
            if k.tag == tag then return k end
            local r = findTag(k, tag)
            if r then return r end
        end
    end
end

-- main entry. returns { title=, html=, text_len=, blocks= } or nil, err
function X.extract(html, url)
    local root, meta = X.parse(html)
    local tnode = findTag(root, "title")
    local title = tnode and plain(tnode) or meta["og:title"]
    if not title or title == "" then title = meta["og:title"] end
    local best = pickBest(root)
    if not best then
        best = findTag(root, "body") or root
    end
    local h1n = findTag(best, "h1")
    if h1n then
        local h = plain(h1n)
        if #h >= 5 and (title or ""):lower():find(h:lower(), 1, true) then title = h end
    end
    local blocks, textlen = {}, 0
    local title_l = (title or ""):lower()
    local buf = {}
    local function flush(wrap)
        if #buf == 0 then return end
        local s = clean(table.concat(buf))
        buf = {}
        if s ~= "" then
            blocks[#blocks + 1] = "<p>" .. X.escape(s) .. "</p>"
            textlen = textlen + #s
        end
    end
    local first_h1 = true
    local function walk(node, top)
        for _, k in ipairs(node.kids) do
            if type(k) == "string" then
                buf[#buf + 1] = k
            else
                local t = k.tag
                if SKIP[t] or (not top and isJunk(k) and k ~= best) then
                    -- dropped
                elseif t == "br" then
                    buf[#buf + 1] = " "
                elseif INLINE[t] then
                    walk(k)
                elseif HEAD[t] then
                    flush()
                    local s = plain(k)
                    if s ~= "" then
                        local sl = s:lower()
                        if t == "h1" and first_h1 and title_l ~= "" and (title_l:find(sl, 1, true) or sl:find(title_l, 1, true)) then
                            first_h1 = false
                        else
                            blocks[#blocks + 1] = "<" .. t .. ">" .. X.escape(s) .. "</" .. t .. ">"
                            textlen = textlen + #s
                        end
                    end
                elseif t == "pre" then
                    flush()
                    local s = table.concat(textOf(k))
                    s = X.decode(s)
                    if s:match("%S") then
                        blocks[#blocks + 1] = "<pre>" .. X.escape(s) .. "</pre>"
                        textlen = textlen + #s
                    end
                elseif LEAF[t] then
                    flush()
                    local s = plain(k)
                    if s ~= "" then
                        blocks[#blocks + 1] = "<p>" .. X.escape(s) .. "</p>"
                        textlen = textlen + #s
                    end
                elseif t == "li" then
                    flush()
                    local has_block = false
                    for _, c in ipairs(k.kids) do
                        if type(c) == "table" and BLOCKCHILD[c.tag] then has_block = true break end
                    end
                    if has_block then
                        walk(k)
                        flush()
                    else
                        local s = plain(k)
                        if s ~= "" then
                            blocks[#blocks + 1] = "<li>" .. X.escape(s) .. "</li>"
                            textlen = textlen + #s
                        end
                    end
                elseif t == "ul" or t == "ol" then
                    flush()
                    local mark = #blocks
                    walk(k)
                    flush()
                    if #blocks > mark then
                        table.insert(blocks, mark + 1, "<" .. t .. ">")
                        blocks[#blocks + 1] = "</" .. t .. ">"
                    end
                elseif t == "blockquote" then
                    flush()
                    local mark = #blocks
                    walk(k)
                    flush()
                    if #blocks > mark then
                        table.insert(blocks, mark + 1, "<blockquote>")
                        blocks[#blocks + 1] = "</blockquote>"
                    end
                else
                    flush()
                    walk(k)
                    flush()
                end
            end
        end
    end
    walk(best, true)
    flush()
    if textlen < 40 then return nil, "No readable text found on this page" end
    title = clean(title or "")
    if title == "" then title = url and url:gsub("^https?://", ""):gsub("/.*$", "") or "Untitled" end
    local doc = {
        "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\">\n",
        "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n",
        "<title>", X.escape(title), "</title>\n",
        url and ("<meta name=\"source\" content=\"" .. X.escape(url):gsub('"', "&quot;") .. "\">\n") or "",
        "<style>body{font-family:serif;line-height:1.5;margin:1em auto;max-width:40em;padding:0 0.8em}",
        "h1,h2,h3,h4{line-height:1.25}pre{white-space:pre-wrap;font-size:0.9em}",
        "blockquote{margin:0.8em 0 0.8em 1em;padding-left:0.8em;border-left:3px solid #888}",
        ".src{font-size:0.8em;color:#555}</style></head><body>\n",
        "<h1>", X.escape(title), "</h1>\n",
        url and ("<p class=\"src\">" .. X.escape(url) .. "</p>\n") or "",
        table.concat(blocks, "\n"),
        "\n</body></html>\n",
    }
    return { title = title, html = table.concat(doc), text_len = textlen, charset = meta.charset }
end

return X
