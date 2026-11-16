-- kt_snoo text: Reddit markdown (API) and feed HTML (RSS) -> paragraphs for the e-ink renderer.
-- A paragraph is { t = "text", s = style } with style one of
--   "p" plain, "h" heading, "q" quote, "li" list item, "code" preformatted, "hr" rule.
-- Links are collected separately: { {text, url}, ... } so the reader can offer them as a list.
local util = require("util")

local T = {}

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", mdash = "—", ndash = "–",
    hellip = "…", rsquo = "’", lsquo = "‘", rdquo = "”", ldquo = "“", copy = "©", deg = "°", eacute = "é",
    times = "×", euro = "€", pound = "£", trade = "™", reg = "®", middot = "·", bull = "•", laquo = "«", raquo = "»" }
function T.unescape(s)
    if not s or s == "" then return "" end
    s = s:gsub("&#[xX](%x+);", function(h) local n = tonumber(h, 16); return n and util.unicodeCodepointToUtf8(n) or "" end)
    s = s:gsub("&#(%d+);", function(d) local n = tonumber(d); return n and util.unicodeCodepointToUtf8(n) or "" end)
    s = s:gsub("&(%a+);", function(e) return ENT[e] or ("&" .. e .. ";") end)
    return s
end

-- zero-width and odd spaces Reddit users love
local function tidy(s)
    s = s:gsub("\226\128\139", "")   -- U+200B zero width space
    s = s:gsub("\194\160", " ")      -- nbsp
    s = s:gsub("[ \t]+", " ")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- ---------------------------------------------------------------- markdown
local function inline(s, links)
    -- links [text](url "title") and <url>
    s = s:gsub("%[([^%]]*)%]%(%s*<?([^%s%)>]+)>?[^%)]*%)", function(text, url)
        text = text ~= "" and text or url
        links[#links + 1] = { text, url }
        return text
    end)
    s = s:gsub("<(https?://[^>%s]+)>", function(url) links[#links + 1] = { url, url }; return url end)
    -- bare urls (not already captured)
    for url in s:gmatch("https?://[%w%-%._~:/%?#%[%]@!%$&'%*%+,;=%%]+") do
        local seen = false
        for _, l in ipairs(links) do if l[2] == url then seen = true break end end
        if not seen then links[#links + 1] = { url, url } end
    end
    -- spoilers, emphasis, strike, code, superscript
    s = s:gsub(">!(.-)!<", "[spoiler: %1]")
    s = s:gsub("%*%*%*(.-)%*%*%*", "%1"):gsub("%*%*(.-)%*%*", "%1"):gsub("__(.-)__", "%1")
    s = s:gsub("~~(.-)~~", "%1")
    s = s:gsub("(%s)%*([^%s%*][^%*]-)%*", "%1%2"):gsub("^%*([^%s%*][^%*]-)%*", "%1")
    s = s:gsub("(%s)_([^%s_][^_]-)_([%s%p])", "%1%2%3"):gsub("^_([^%s_][^_]-)_([%s%p])", "%1%2")
    s = s:gsub("`([^`]+)`", "%1")
    s = s:gsub("%^%(([^%)]*)%)", "%1"):gsub("%^(%S)", "%1")
    s = s:gsub("\\([%*_%[%]%(%)#>~`%^\\|%-%.!])", "%1")
    return T.unescape(s)
end

function T.markdown(md)
    local paras, links = {}, {}
    if not md or md == "" then return paras, links end
    md = md:gsub("\r\n", "\n")
    local cur, cur_style = {}, "p"
    local function flush()
        if #cur > 0 then
            local text = tidy(inline(table.concat(cur, " "):gsub(" ?\1 ?", "\n"), links))
            if text ~= "" then paras[#paras + 1] = { t = text, s = cur_style } end
        end
        cur, cur_style = {}, "p"
    end
    local in_code, code = false, {}
    for line in (md .. "\n"):gmatch("(.-)\n") do
        if in_code then
            if line:find("^%s*```") then
                in_code = false
                paras[#paras + 1] = { t = table.concat(code, "\n"), s = "code" }
                code = {}
            else code[#code + 1] = line end
        elseif line:find("^%s*```") then
            flush(); in_code = true
        elseif line:find("^    ") and #cur == 0 and not line:find("^%s*[%*%-%+] ") and not line:find("^%s*%d+[%.%)] ") then
            -- indented code block
            local last = paras[#paras]
            local text = line:sub(5)
            if last and last.s == "code" and last.indented then last.t = last.t .. "\n" .. text
            else paras[#paras + 1] = { t = text, s = "code", indented = true } end
        elseif line:find("^%s*$") then
            flush()
        elseif line:find("^%s*#+%s") then
            flush()
            cur, cur_style = { (line:gsub("^%s*#+%s*", ""):gsub("%s*#+%s*$", "")) }, "h"
            flush()
        elseif line:find("^%s*[%-%*_]%s*[%-%*_]%s*[%-%*_][%s%-%*_]*$") then
            flush(); paras[#paras + 1] = { t = "", s = "hr" }
        elseif line:find("^%s*>") then
            if cur_style ~= "q" then flush() end
            cur_style = "q"
            local text = line:gsub("^%s*>[>%s]*", "")
            if text == "" then flush(); cur_style = "q" else cur[#cur + 1] = text end
        elseif line:find("^%s*[%*%-%+]%s+") then
            flush()
            local indent = #(line:match("^(%s*)"))
            local lvl = math.floor(indent / 2)
            cur, cur_style = { string.rep("\226\128\131\226\128\131", lvl) .. (lvl > 0 and "◦ " or "• ") .. line:gsub("^%s*[%*%-%+]%s+", "") }, "li"
        elseif line:find("^%s*%d+[%.%)]%s+") then
            flush()
            local n = line:match("^%s*(%d+)")
            cur, cur_style = { n .. ". " .. line:gsub("^%s*%d+[%.%)]%s+", "") }, "li"
        elseif line:find("^%s*|") or (line:find("|") and line:find("^%s*:?%-%-")) then
            -- table row (skip the |---|---| separator)
            if not line:find("^[%s|:%-]+$") then
                flush()
                local cells = {}
                for c in line:gsub("^%s*|", ""):gsub("|%s*$", ""):gmatch("[^|]+") do cells[#cells + 1] = tidy(c) end
                cur, cur_style = { table.concat(cells, "  │  ") }, "p"
                flush()
            end
        else
            if line:find("  $") or line:find("\\$") then
                cur[#cur + 1] = line:gsub("\\$", "") .. "\1"
            else
                cur[#cur + 1] = line
            end
        end
    end
    if in_code and #code > 0 then paras[#paras + 1] = { t = table.concat(code, "\n"), s = "code" } end
    flush()
    return paras, links
end

-- ---------------------------------------------------------------- HTML (feeds)
local BLOCK = { p = true, div = true, li = true, blockquote = true, pre = true, h1 = true, h2 = true, h3 = true,
    h4 = true, h5 = true, h6 = true, tr = true, table = true, ul = true, ol = true, hr = true, br = true }
function T.html(html)
    local paras, links = {}, {}
    if not html or html == "" then return paras, links end
    html = html:gsub("<!%-%-.-%-%->", "")
    local cur, quote, pre, heading = {}, 0, false, false
    local lists = {}
    local link_href, link_text
    local function flush()
        local text = table.concat(cur)
        cur = {}
        if pre then
            text = T.unescape(text):gsub("^\n+", ""):gsub("\n+$", "")
            if text ~= "" then paras[#paras + 1] = { t = text, s = "code" } end
            return
        end
        text = tidy(T.unescape(text):gsub("\n", " "))
        text = text:gsub(" ?\1 ?", "\n")
        if text == "" then return end
        local s = heading and "h" or (quote > 0 and "q") or (#lists > 0 and "li") or "p"
        paras[#paras + 1] = { t = text, s = s }
    end
    local pos = 1
    while pos <= #html do
        local a, b, slash, tag, attrs = html:find("<(/?)(%w+)([^>]*)>", pos)
        if not a then
            cur[#cur + 1] = html:sub(pos)
            break
        end
        if a > pos then
            local txt = html:sub(pos, a - 1)
            cur[#cur + 1] = txt
            if link_href then link_text = (link_text or "") .. txt end
        end
        tag = tag:lower()
        local closing = slash == "/"
        if tag == "br" then
            cur[#cur + 1] = pre and "\n" or "\1"
        elseif tag == "a" then
            if not closing then
                link_href = T.unescape(attrs:match('href="([^"]*)"') or "")
                link_text = ""
            elseif link_href then
                if link_href ~= "" and not link_href:find("^#") then
                    local text = tidy(T.unescape((link_text or ""):gsub("<[^>]+>", "")))
                    links[#links + 1] = { text ~= "" and text or link_href, link_href }
                end
                link_href = nil
            end
        elseif tag == "img" then
            local alt = attrs:match('alt="([^"]*)"')
            if alt and alt ~= "" then cur[#cur + 1] = "[" .. alt .. "]" end
        elseif tag == "hr" then
            flush(); paras[#paras + 1] = { t = "", s = "hr" }
        elseif tag == "td" or tag == "th" then
            if closing then cur[#cur + 1] = "  │  " end
        elseif tag == "del" or tag == "span" and attrs:find("md%-spoiler") then
            if not closing and tag == "span" then cur[#cur + 1] = "[spoiler: " elseif closing and tag == "span" then cur[#cur + 1] = "]" end
        elseif BLOCK[tag] then
            flush()
            if tag == "blockquote" then quote = quote + (closing and -1 or 1); if quote < 0 then quote = 0 end
            elseif tag == "pre" then pre = not closing
            elseif tag:find("^h%d") then heading = not closing
            elseif tag == "ul" or tag == "ol" then
                if closing then table.remove(lists) else lists[#lists + 1] = { ordered = tag == "ol", n = 0 } end
            elseif tag == "li" and not closing then
                local l = lists[#lists]
                local ind = string.rep("\226\128\131\226\128\131", math.max(0, #lists - 1))
                if l and l.ordered then l.n = l.n + 1; cur[#cur + 1] = ind .. l.n .. ". "
                else cur[#cur + 1] = ind .. "• " end
            end
        end
        pos = b + 1
    end
    flush()
    -- trailing "│" from table cells
    for _, p in ipairs(paras) do p.t = p.t:gsub("%s*│%s*$", "") end
    return paras, links
end

-- split a very long paragraph into chunks (keeps pages from overflowing)
function T.chunks(text, max)
    if #text <= max then return { text } end
    local out, rest = {}, text
    while #rest > max do
        local cut
        local window = rest:sub(1, max)
        for i = #window, math.floor(max * 0.5), -1 do
            local c = window:sub(i, i)
            if (c == "." or c == "!" or c == "?" or c == "\n") and rest:sub(i + 1, i + 1):find("^%s") then cut = i break end
        end
        if not cut then
            for i = #window, math.floor(max * 0.5), -1 do
                if window:sub(i, i) == " " then cut = i break end
            end
        end
        if not cut then
            cut = max
            -- don't split a UTF-8 sequence
            while cut > 1 and rest:byte(cut + 1) and rest:byte(cut + 1) >= 0x80 and rest:byte(cut + 1) < 0xC0 do cut = cut - 1 end
        end
        out[#out + 1] = rest:sub(1, cut):gsub("%s+$", "")
        rest = rest:sub(cut + 1):gsub("^%s+", "")
    end
    if rest ~= "" then out[#out + 1] = rest end
    return out
end

-- ---------------------------------------------------------------- formatting
function T.ago(t)
    if not t then return "" end
    local d = os.time() - t
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    if d < 86400 then return math.floor(d / 3600) .. "h" end
    if d < 86400 * 30 then return math.floor(d / 86400) .. "d" end
    if d < 86400 * 365 then return math.floor(d / (86400 * 30)) .. "mo" end
    return math.floor(d / (86400 * 365)) .. "y"
end
function T.num(n)
    n = tonumber(n) or 0
    local a = math.abs(n)
    if a >= 1e6 then return (string.format("%.1fm", n / 1e6):gsub("%.0m", "m")) end
    if a >= 1e4 then return string.format("%dk", math.floor(n / 1000)) end
    if a >= 1e3 then return (string.format("%.1fk", n / 1000):gsub("%.0k", "k")) end
    return tostring(math.floor(n))
end

return T
