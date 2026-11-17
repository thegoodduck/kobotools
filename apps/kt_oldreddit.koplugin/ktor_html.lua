-- kt_oldreddit: parse old.reddit.com HTML pages (pure Lua, no KOReader deps -> unit-testable).
--   P.listing(html)  -> { posts = {post...}, after = "t3_..."|nil, session }
--   P.thread(html)   -> { post = post (+ selftext, images), comments = {c...}, session }
--   P.session(html)  -> { user = "name"|nil, modhash = "..."|nil }
--   P.subs(html)     -> { "kobo", ... }  (subscribed list in the header drop-down)
--   P.text(md_html)  -> plain text with link list
local P = {}

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", mdash = "—", ndash = "–",
    hellip = "…", rsquo = "’", lsquo = "‘", rdquo = "”", ldquo = "“", rsaquo = "›", lsaquo = "‹", copy = "©",
    deg = "°", times = "×", middot = "·", bull = "•", trade = "™", reg = "®", euro = "€", pound = "£" }
local function utf8char(n)
    if n < 0x80 then return string.char(n)
    elseif n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64)
    elseif n < 0x10000 then
        return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
    elseif n < 0x110000 then
        return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
            0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
    end
    return ""
end
function P.unescape(s)
    if not s then return "" end
    s = s:gsub("&#[xX](%x+);", function(h) return utf8char(tonumber(h, 16) or 63) end)
    s = s:gsub("&#(%d+);", function(d) return utf8char(tonumber(d) or 63) end)
    s = s:gsub("&(%a+);", function(e) return ENT[e] or ("&" .. e .. ";") end)
    return s
end
local U = P.unescape

local function attr(tag, name)
    local v = tag:match("%s" .. name:gsub("%-", "%%-") .. "=\"([^\"]*)\"")
    if v == nil then v = tag:match("%s" .. name:gsub("%-", "%%-") .. "='([^']*)'") end
    return v and U(v) or nil
end
P.attr = attr

-- end of the <div ...> starting at `s`; returns index of '>'
local function tagEnd(html, s) return html:find(">", s, true) end

-- inner HTML of the div whose open tag ends at `open_end` (balanced <div> counting)
local function innerDiv(html, open_end)
    local depth, pos = 1, open_end + 1
    while true do
        local a, b, close = html:find("<(/?)div[%s>]", pos)
        if not a then return html:sub(open_end + 1), #html end
        if close == "/" then
            depth = depth - 1
            if depth == 0 then return html:sub(open_end + 1, a - 1), a end
        else
            depth = depth + 1
        end
        pos = b
    end
end
P.innerDiv = innerDiv

-- ------------------------------------------------------------------ markdown html -> text
function P.text(h, links)
    if not h then return "" end
    links = links or {}
    h = h:gsub("<!%-%-.-%-%->", "")
    h = h:gsub("<pre>%s*<code>(.-)</code>%s*</pre>", function(c)
        return "\n" .. c:gsub("\n$", ""):gsub("([^\n]*)", "    %1") .. "\n\n"
    end)
    h = h:gsub("<blockquote>(.-)</blockquote>", function(q)
        local t = P.text(q, links)
        return "\n" .. t:gsub("([^\n]+)", "▌ %1") .. "\n\n"
    end)
    h = h:gsub("<a%s[^>]-href=\"([^\"]*)\"[^>]*>(.-)</a>", function(href, label)
        href = U(href)
        local l = U(label:gsub("<[^>]+>", ""))
        if href:find("^/") then href = "https://old.reddit.com" .. href end
        if href:find("^https?://") then
            if l == href or l == "" then
                links[#links + 1] = href
                return l ~= "" and l or href
            end
            links[#links + 1] = href
            return l .. " [" .. #links .. "]"
        end
        return l
    end)
    h = h:gsub("<h%d[^>]*>(.-)</h%d>", "\n%1\n")
    h = h:gsub("<li[^>]*>", "\n • "):gsub("</li>", "")
    h = h:gsub("<hr%s*/?>", "\n────────\n")
    h = h:gsub("<br%s*/?>", "\n"):gsub("</p>", "\n\n"):gsub("<p[^>]*>", "")
    h = h:gsub("<tr[^>]*>", "\n"):gsub("</t[dh]>", " | ")
    h = h:gsub("<[^>]+>", "")
    h = U(h)
    h = h:gsub("\r", ""):gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n")
    return (h:gsub("^%s+", ""):gsub("%s+$", "")), links
end

-- ------------------------------------------------------------------ session
function P.session(html)
    local s = {}
    local logged = html:match('"logged":%s*"([^"]+)"')
    if logged then s.user = logged end
    local mh = html:match('"modhash":%s*"([^"]*)"')
    if mh and mh ~= "" then s.modhash = mh end
    s.mail = html:find('class="havemail"', 1, true) ~= nil
    if not s.modhash then
        local uh = html:match('name="uh"%s+value="([^"]+)"')
        if uh and uh ~= "" then s.modhash = uh end
    end
    return s
end

function P.subs(html)
    local out, seen = {}, {}
    local skip = { popular = true, all = true, random = true, users = true, friends = true, mod = true }
    local function scan(block)
        for name in (block or ""):gmatch('href="[^"]-/r/([%w_]+)/?"') do
            if not seen[name:lower()] and not skip[name:lower()] then
                seen[name:lower()] = true; out[#out + 1] = name
            end
        end
    end
    -- signed in: "my subreddits" drop-down; otherwise the default subreddit bar
    scan(html:match('<div class="drop%-choices srdrop">(.-)</div>'))
    if #out == 0 then scan(html:match('<div class="sr%-list">(.-)</div>')) end
    return out
end

-- ------------------------------------------------------------------ posts
local function iso2epoch(s)
    local y, mo, d, h, mi, se = (s or ""):match("(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
    if not y then return nil end
    -- days from civil (UTC), no os.time timezone games
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    if mo <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (mo + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(se)
end
P.iso2epoch = iso2epoch

local function voteState(seg)
    local mc = seg:match('<div class="midcol (%a+)')
    if mc == "likes" then return 1 elseif mc == "dislikes" then return -1 end
    return 0
end

-- NSFW: Reddit hands out blurred previews ("...&blur=40&...", signed, so the parameter can't simply be
-- dropped). The original upload on i.redd.it is never blurred: use it instead. External previews have
-- no unblurred twin (nil -> the caller falls back to the post's own link).
local function unblur(u)
    if not u or not u:find("[?&]blur=") then return u end
    local id, ext = u:match("^https://preview%.redd%.it/([%w_%-]+)%.(%a+)")
    if id then return "https://i.redd.it/" .. id .. "." .. ext end
    return nil
end
P.unblur = unblur

local function parsePost(tag, body)
    local p = {
        name = attr(tag, "data-fullname"), author = attr(tag, "data-author"), sub = attr(tag, "data-subreddit"),
        url = attr(tag, "data-url"), permalink = attr(tag, "data-permalink"), domain = attr(tag, "data-domain"),
        comments = tonumber(attr(tag, "data-comments-count") or ""), score = tonumber(attr(tag, "data-score") or ""),
        nsfw = attr(tag, "data-nsfw") == "true", promoted = attr(tag, "data-promoted") == "true",
        gallery = attr(tag, "data-is-gallery") == "true",
    }
    local cls = attr(tag, "class") or ""
    p.stickied = cls:find("stickied") ~= nil
    p.is_self = cls:find(" self ") ~= nil or (p.domain or ""):find("^self%.") ~= nil
    local ts = tonumber(attr(tag, "data-timestamp") or "")
    p.time = ts and math.floor(ts / 1000) or nil
    body = body or ""
    p.title = U((body:match('<a class="title[^"]*"[^>]*>(.-)</a>') or "(untitled)"):gsub("<[^>]+>", ""))
    p.flair = body:match('<span class="linkflairlabel[^"]*"[^>]-title="([^"]*)"')
    if p.flair then p.flair = U(p.flair) end
    local th = body:match('<a class="thumbnail[^>]*>%s*<img src="([^"]+)"')
    if th then p.thumb = (th:find("^//") and "https:" or "") .. U(th) end
    p.likes = voteState(body)
    if p.url and p.url:find("^/") then p.url = "https://old.reddit.com" .. p.url end
    local kind = tag:match("data%-kind=['\"](%w+)")
    local u = p.url or ""
    if p.gallery then p.media = "gallery"
    elseif kind == "video" or (p.domain or ""):find("v%.redd%.it") then p.media = "video"
    elseif u:find("i%.redd%.it/") or u:find("i%.imgur%.com/.+%.%a+$") or u:lower():find("%.jpe?g$") or u:lower():find("%.png$") then p.media = "image" end
    -- NSFW thumbnails come blurred (or as a placeholder): show the picture itself, scaled down
    if p.nsfw and p.media == "image" then p.thumb = u
    elseif p.thumb then p.thumb = unblur(p.thumb) or p.thumb end
    return p
end

-- iterate top-level things of a given data-type: returns list of {tag=, inner=, s=, e=}
local function things(html, dtype, from, to)
    local out = {}
    local pos = from or 1
    to = to or #html
    while true do
        local a = html:find('<div class="[^"]*%f[%w]thing%f[^%w]', pos)
        if not a or a > to then break end
        local te = tagEnd(html, a)
        local tag = html:sub(a, te)
        if attr(tag, "data-type") == dtype then
            local inner, ce = innerDiv(html, te)
            out[#out + 1] = { tag = tag, inner = inner, s = a, e = ce }
            pos = ce
        else
            pos = te
        end
    end
    return out
end

function P.listing(html)
    local res = { posts = {}, session = P.session(html) }
    local site = html:find('<div id="siteTable"', 1, true) or html:find('class="sitetable', 1, true) or 1
    for _, t in ipairs(things(html, "link", site)) do
        local p = parsePost(t.tag, t.inner)
        if p.name and not p.promoted then res.posts[#res.posts + 1] = p end
    end
    local nxt = html:match('<span class="next%-button"><a href="([^"]+)"')
    if nxt then res.after = U(nxt):match("[?&]after=([%w_]+)") ; res.next_url = U(nxt) end
    return res
end


local function collectImages(seg, out, seen)
    local found = {}
    for _, pat in ipairs({ 'https://i%.redd%.it/[^"%s<>\']+', 'https://preview%.redd%.it/[^"%s<>\']+' }) do
        for u in seg:gmatch(pat) do found[#found + 1] = { seg:find(u, 1, true) or 0, u } end
    end
    table.sort(found, function(x, y) return x[1] < y[1] end)
    for _, f in ipairs(found) do
        local u = unblur(U(f[2]))
        local key = u and u:match("^[^?]+")
        if key and not seen[key] and (u:find("%.jpe?g") or u:find("%.png") or u:find("%.gif") or u:find("%.webp")) then
            seen[key] = true; out[#out + 1] = u
        end
    end
end

-- best signed preview URL for one image id: the widest one up to 1200 px (screen-sized, light on
-- memory), else the smallest larger one. Covers preview.redd.it and external-preview.redd.it.
local function bestPreview(seg, id)
    if not id or id == "" then return nil end
    local esc = id:gsub("[%p]", "%%%0")
    local blurred
    local function pick(allow_crop)
        local best, bw, over, ow
        for _, host in ipairs({ "preview", "external%-preview" }) do
            for u in seg:gmatch("https://" .. host .. "%.redd%.it/" .. esc .. "%.%a+%?[^\"%s<>']+") do
                u = U(u)
                if u:find("[?&]blur=") then blurred = blurred or u
                elseif allow_crop or not u:find("crop=", 1, true) then
                    local w = tonumber(u:match("[?&]width=(%d+)") or "") or 0
                    if w <= 1200 then
                        if not bw or w > bw then best, bw = u, w end
                    elseif not ow or w < ow then over, ow = u, w end
                end
            end
        end
        if best and bw >= 400 then return best end
        return over or best
    end
    return pick(false) or pick(true) or unblur(blurred)
end
P.bestPreview = bestPreview

-- ------------------------------------------------------------------ comments
function P.thread(html)
    local res = { comments = {}, session = P.session(html) }
    local site = html:find('<div id="siteTable', 1, true) or 1
    local lt = things(html, "link", site)[1]
    if lt then
        local p = parsePost(lt.tag, lt.inner)
        local ex = lt.inner:find('<div class="expando', 1, true)
        if ex then
            local md = lt.inner:find('<div class="md">', ex, true)
            if md then
                local inner = innerDiv(lt.inner, md + #'<div class="md">' - 1)
                p.links = {}
                p.selftext = P.text(inner, p.links)
            end
        end
        -- media comes only from the post itself, never from the comments below it
        local post_area = html:sub(1, (html:find('<div class="commentarea"', 1, true) or #html) - 1)
        p.images = {}
        local seen = {}
        local function add(u) if u and not seen[u:match("^[^?]+")] then seen[u:match("^[^?]+")] = true; p.images[#p.images + 1] = u end end
        if p.media == "gallery" then
            for id in (post_area:match('data%-media%-ids="([^"]+)"') or ""):gmatch("[%w_%-]+") do add(bestPreview(post_area, id)) end
        elseif p.media == "image" then
            local id = (p.url or ""):match("i%.redd%.it/([%w_%-]+)%.")
            add(bestPreview(post_area, id) or p.url)
        elseif p.media == "video" then
            p.video = { hls = post_area:match('data%-hls%-url="([^"]+)"'), mp4 = post_area:match('data%-seek%-preview%-url="([^"]+)"') }
            if p.video.hls then p.video.hls = U(p.video.hls) end
            local tid = (p.thumb or ""):match("redd%.it/([%w_%-]+)%.")
            p.poster = bestPreview(post_area, tid) or p.thumb
        end
        -- pictures inside the post's own text (self posts)
        local before = #p.images
        if p.is_self then collectImages(lt.inner, p.images, seen) end
        if #p.images == 0 and before == 0 and p.media and p.thumb then p.images[1] = p.poster or p.thumb end
        res.post = p
    end
    -- walk all comment / morechildren things with a div-depth stack
    local area_start = html:find('<div class="commentarea"', 1, true) or (lt and lt.e) or 1
    local depth, pos = 0, area_start
    local stack = {}           -- { depth=, c= }
    local md = nil             -- { depth=, start=, c= }
    while true do
        local a, b, close = html:find("<(/?)div[%s>]", pos)
        if not a then break end
        if close == "/" then
            if md and depth == md.depth then
                md.c.body, md.c.links = P.text(html:sub(md.start, a - 1), {})
                md = nil
            end
            if stack[#stack] and stack[#stack].depth == depth then stack[#stack] = nil end
            depth = depth - 1
            pos = b + 1
        else
            depth = depth + 1
            local te = tagEnd(html, a)
            local tag = html:sub(a, te)
            local cls = attr(tag, "class") or ""
            local dt = attr(tag, "data-type")
            if (dt == "comment" or dt == "morechildren" or dt == "message") and cls:find("thing") then
                local c = { name = attr(tag, "data-fullname"), author = attr(tag, "data-author") or "[deleted]",
                    permalink = attr(tag, "data-permalink"), depth = #stack, kind = dt,
                    collapsed = cls:find("collapsed") and not cls:find("noncollapsed") or nil }
                if dt == "morechildren" then
                    local seg = html:sub(te, te + 1500)
                    c.more = U((seg:match('class="button"[^>]*>(.-)</a>') or "load more comments"):gsub("<[^>]+>", ""))
                    local parent = stack[#stack] and stack[#stack].c
                    c.parent_permalink = parent and parent.permalink
                end
                res.comments[#res.comments + 1] = c
                stack[#stack + 1] = { depth = depth, c = c }
                -- header: score, time, vote state (up to the body); "load more" rows have none
                local seg = dt == "morechildren" and "" or html:sub(te, te + 4000)

                local cut = seg:find('<div class="usertext%-body') or seg:find('<div class="md">')
                if cut then seg = seg:sub(1, cut) end
                c.score = tonumber(seg:match('<span class="score unvoted" title="(%-?%d+)"') or "")
                c.time = iso2epoch(seg:match('datetime="([^"]+)"'))
                c.likes = voteState(seg)
                c.op = seg:find('class="author[^"]-submitter') ~= nil
                c.subject = seg:match('<p class="subject">(.-)</p>')
                if c.subject then c.subject = U(c.subject:gsub("<[^>]+>", "")) end
            elseif not md and stack[#stack] and not stack[#stack].c.body and cls == "md"
                    and stack[#stack].c.kind ~= "morechildren" then
                md = { depth = depth, start = te + 1, c = stack[#stack].c }
            end
            pos = te + 1
        end
    end
    return res
end

return P
