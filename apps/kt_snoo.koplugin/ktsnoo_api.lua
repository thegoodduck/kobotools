-- kt_snoo data layer: Reddit through two doors.
--   "api"  Reddit's official OAuth API (oauth.reddit.com). Needs a Reddit app's client ID; with the
--          app's secret + your username/password (a "script" app) you are signed in and can vote,
--          save, reply and see your home feed. Without them, an "installed app" client ID browses
--          anonymously.
--   "rss"  No setup: Reddit's public Atom feeds. Read-only, no scores, flat comments, and Reddit
--          allows only about one feed request a minute, so responses are cached on disk.
-- Every call returns result or nil, err[, retry_seconds]. Never throws.
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local T = require("ktsnoo_text")

local A = { VERSION = "1.0" }
-- Test hook for the desktop harness only: KTSNOO_MOCK=<dir> answers API calls from <dir>/<path>.json.
local MOCK = os.getenv("KTSNOO_MOCK")
if MOCK == "" then MOCK = nil end
local CACHE_TTL = 15 * 60 -- seconds an RSS response is reused
local rate_until = 0      -- RSS: no feed requests before this time

local function now() return os.time() end
local function enc(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end
A.enc = enc
local function query(params)
    local parts = {}
    for k, v in pairs(params or {}) do
        if v ~= nil and v ~= "" then parts[#parts + 1] = enc(k) .. "=" .. enc(v) end
    end
    table.sort(parts)
    return table.concat(parts, "&")
end

-- ---------------------------------------------------------------- settings
function A.init(settings, dir)
    A.st, A.dir = settings, dir
    A.cfg = A.st:readSetting("account") or {}
    for _, k in ipairs({ "client_id", "secret", "username", "password" }) do A.cfg[k] = A.cfg[k] or "" end
    if not A.cfg.device_id or #A.cfg.device_id < 20 then
        local t = {}
        math.randomseed(os.time() + math.floor(os.clock() * 1e6))
        for i = 1, 24 do t[i] = string.char(97 + math.random(0, 25)) end
        A.cfg.device_id = table.concat(t)
    end
    A.cache_dir = dir .. "/cache"
    if lfs.attributes(A.cache_dir, "mode") ~= "directory" then lfs.mkdir(A.cache_dir) end
    A.importLoginFile()
end
function A.save()
    A.st:saveSetting("account", A.cfg)
    A.st:flush()
end

-- Credentials can be dropped on the Kobo over USB as .kobotools/snoo/login.txt:
--   client_id=...  secret=...  username=...  password=...   (one per line; the file is deleted after import)
function A.importLoginFile()
    local path = A.dir .. "/login.txt"
    local f = io.open(path, "r")
    if not f then return false end
    local got = {}
    for line in f:lines() do
        local k, v = line:match("^%s*([%w_]+)%s*[=:]%s*(.-)%s*$")
        if k then got[k:lower()] = v end
    end
    f:close()
    if got.client_id and got.client_id ~= "" then
        A.prev_cfg = {}
        for k, v in pairs(A.cfg) do A.prev_cfg[k] = v end
        for _, k in ipairs({ "client_id", "secret", "username", "password" }) do A.cfg[k] = got[k] or "" end
        A.cfg.token, A.cfg.token_exp, A.cfg.me = nil, nil, nil
        A.save()
        os.remove(path)
        A.imported = true
        return true
    end
    return false
end

function A.mode() return (A.cfg.client_id ~= "" or MOCK) and "api" or "rss" end
function A.isApi() return A.mode() == "api" end
-- signed in = script app with a password (anonymous API clients cannot vote/save/reply)
function A.signedIn() return MOCK ~= nil or (A.isApi() and A.cfg.secret ~= "" and A.cfg.username ~= "" and A.cfg.password ~= "") end
function A.userAgent()
    local ua = "kobo:kobotools.snoo:" .. A.VERSION
    if A.cfg.username ~= "" then ua = ua .. " (by /u/" .. A.cfg.username .. ")" end
    return ua
end

-- ---------------------------------------------------------------- HTTP
-- returns body, code, headers  or nil, errmsg
function A.http(method, url, headers, body, max_bytes)
    local ok, b, code, rh = pcall(function()
        local socketutil = require("socketutil")
        local ltn12 = require("ltn12")
        local hdrs = {}
        for k, v in pairs(headers or {}) do hdrs[k] = v end
        hdrs["User-Agent"] = hdrs["User-Agent"] or A.userAgent()
        hdrs["Accept-Encoding"] = "identity"
        if body then
            hdrs["Content-Type"] = hdrs["Content-Type"] or "application/x-www-form-urlencoded"
            hdrs["Content-Length"] = tostring(#body)
        end
        for _hop = 1, 5 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(15, 60)
            local req = { url = url, method = method, headers = hdrs, sink = socketutil.table_sink(sink) }
            if body then req.source = ltn12.source.string(body) end
            local r, c, h = http.request(req)
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(c) end
            if method == "GET" and type(c) == "number" and c >= 301 and c <= 308 and h and h.location then
                local loc = h.location
                if loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc end
                url = loc
            else
                local s = table.concat(sink)
                if max_bytes and #s > max_bytes then return nil, "too large" end
                return s, c, h or {}
            end
        end
        return nil, "too many redirects"
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(b)
    end
    return b, code, rh
end

local function decodeJSON(s)
    local rapidjson = require("rapidjson")
    local ok, data = pcall(rapidjson.decode, s)
    if not ok or type(data) ~= "table" then return nil end
    local null = rapidjson.null
    local function clean(t, depth)
        if depth > 40 then return end
        for k, v in pairs(t) do
            if v == null or type(v) == "userdata" or type(v) == "function" then t[k] = nil
            elseif type(v) == "table" then clean(v, depth + 1) end
        end
    end
    clean(data, 0)
    return data
end
A.decodeJSON = decodeJSON

-- ---------------------------------------------------------------- OAuth
local function b64(s) return (require("mime").b64(s)) end

function A.auth(force)
    local c = A.cfg
    if not force and c.token and (c.token_exp or 0) > now() + 60 then return true end
    local body
    if A.signedIn() then
        body = query{ grant_type = "password", username = c.username, password = c.password }
    else
        body = query{ grant_type = "https://oauth.reddit.com/grants/installed_client", device_id = c.device_id }
    end
    local res, code = A.http("POST", "https://www.reddit.com/api/v1/access_token",
        { Authorization = "Basic " .. b64(c.client_id .. ":" .. c.secret) }, body)
    if not res then return nil, code end
    if code == 401 then return nil, "Reddit rejected the client ID / secret (401)" end
    if code == 429 then return nil, "Reddit is rate-limiting sign-in; try again in a minute", 60 end
    local data = decodeJSON(res)
    if not data then return nil, "sign-in failed (HTTP " .. tostring(code) .. ")" end
    if data.error then
        local e = tostring(data.error)
        if e == "invalid_grant" then e = "wrong username or password (with 2FA, type password:123456)"
        elseif e == "unsupported_grant_type" then e = "this client ID is not a 'script' app; password sign-in needs one"
        elseif e == "unauthorized_client" then e = "this client ID is not allowed that kind of sign-in" end
        return nil, e
    end
    if not data.access_token then return nil, "no token in Reddit's answer" end
    c.token, c.token_exp = data.access_token, now() + (tonumber(data.expires_in) or 3600)
    A.save()
    return true
end

-- call the OAuth API. method "GET"/"POST"; path "/r/kobo/hot"; params table.
function A.api(method, path, params, retried)
    if MOCK then
        if method == "POST" and path ~= "/api/comment" then return { json = { errors = {} } } end
        local f = io.open(MOCK .. "/" .. path:gsub("[^%w]", "_") .. ".json", "rb")
        if not f then return nil, "mock: no " .. path end
        local d = decodeJSON(f:read("*a")); f:close()
        return d
    end
    local ok, err, wait = A.auth()
    if not ok then return nil, err, wait end
    params = params or {}
    params.raw_json = 1
    local url = "https://oauth.reddit.com" .. path
    local body
    if method == "GET" then
        local qs = query(params)
        if qs ~= "" then url = url .. (url:find("?", 1, true) and "&" or "?") .. qs end
    else
        params.api_type = params.api_type or "json"
        body = query(params)
    end
    local res, code, rh = A.http(method, url, { Authorization = "bearer " .. A.cfg.token }, body)
    if not res then return nil, code end
    if code == 401 and not retried then
        A.cfg.token = nil
        return A.api(method, path, params, true)
    end
    if code == 429 then
        local w = tonumber(rh and rh["x-ratelimit-reset"]) or 30
        return nil, "Reddit asks us to slow down", w
    end
    if code == 403 then return nil, "forbidden (private, quarantined or banned?)" end
    if code == 404 then return nil, "not found" end
    if code ~= 200 then return nil, "HTTP " .. tostring(code) end
    local data = decodeJSON(res)
    if not data then return nil, "bad answer from Reddit" end
    if data.json and data.json.errors and #data.json.errors > 0 then
        local e = data.json.errors[1]
        return nil, type(e) == "table" and tostring(e[2] or e[1]) or tostring(e)
    end
    return data
end

-- ---------------------------------------------------------------- RSS (no setup)
local function cachePath(url)
    local h = 5381
    for i = 1, #url do h = (h * 33 + url:byte(i)) % 4294967296 end
    return A.cache_dir .. "/" .. string.format("%08x", h) .. ".xml"
end
-- returns body or nil, err, wait_seconds. force = ignore the cache.
function A.rss(url, force)
    local path = cachePath(url)
    local mt = lfs.attributes(path, "modification")
    local function cached()
        local f = io.open(path, "rb")
        if not f then return nil end
        local s = f:read("*a")
        f:close()
        return s
    end
    if mt and not force and now() - mt < CACHE_TTL then
        local s = cached()
        if s and #s > 0 then return s end
    end
    if now() < rate_until then
        return nil, "rate", rate_until - now()
    end
    local body, code, rh = A.http("GET", url, { Accept = "application/atom+xml" })
    if body and rh then
        local rem, reset = tonumber(rh["x-ratelimit-remaining"]), tonumber(rh["x-ratelimit-reset"])
        if rem and rem < 1 and reset then rate_until = now() + reset + 1 end
    end
    if not body then return nil, code end
    if code == 429 then
        local reset = tonumber(rh["x-ratelimit-reset"]) or 60
        rate_until = now() + reset + 1
        return nil, "rate", reset + 1
    end
    if code ~= 200 or #body < 50 then
        if code == 200 then rate_until = now() + 30; return nil, "rate", 30 end
        return nil, "HTTP " .. tostring(code)
    end
    local f = io.open(path, "wb")
    if f then f:write(body); f:close() end
    return body
end
function A.rateWait() return math.max(0, rate_until - now()) end

local function iso2epoch(s)
    local y, mo, d, h, mi, se, sign, oh, om = (s or ""):match("(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)([%+%-]?)(%d*):?(%d*)")
    if not y then return nil end
    -- os.time interprets the table as local time; correct by the local UTC offset
    local t = os.time{ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(se) }
    local utc_t = os.time(os.date("!*t", t))
    t = t + (t - utc_t)
    if sign ~= "" and oh ~= "" then
        local off = (tonumber(oh) * 60 + (tonumber(om) or 0)) * 60
        t = (sign == "+") and (t - off) or (t + off)
    end
    return t
end

local function xmlField(block, tag)
    local v = block:match("<" .. tag .. "[^>]*>(.-)</" .. tag .. ">")
    return v
end

-- parse one Atom <entry> of a post
local function rssPost(e)
    local html = T.unescape(xmlField(e, "content") or "")
    local p = { kind = "rss" }
    p.name = xmlField(e, "id") or ""
    p.id = p.name:gsub("^t3_", "")
    p.title = T.unescape(xmlField(e, "title") or "")
    p.author = (xmlField(e, "name") or ""):gsub("^/u/", "")
    p.sub = e:match('<category term="([^"]+)"') or ""
    p.permalink = e:match('<link href="([^"]+)"') or ""
    p.created = iso2epoch(xmlField(e, "published") or xmlField(e, "updated"))
    p.thumb = e:match('<media:thumbnail url="([^"]+)"')
    if p.thumb then p.thumb = T.unescape(p.thumb) end
    local link = html:match('<span><a href="([^"]+)">%[link%]</a></span>')
    p.url = link and T.unescape(link) or p.permalink
    -- the post body is the <div class="md"> block
    local body = html:match('<!%-%- SC_OFF %-%->(.-)<!%-%- SC_ON %-%->')
    p.html = body or ""
    p.is_self = (p.url == p.permalink) or p.url:find("/comments/" .. p.id, 1, true) ~= nil
    p.domain = p.is_self and ("self." .. p.sub) or (p.url:match("^%a+://([^/]+)") or ""):gsub("^www%.", "")
    if p.url:find("^https?://i%.redd%.it/") or p.url:lower():find("%.jpe?g$") or p.url:lower():find("%.png$") or p.url:lower():find("%.webp$") then
        p.image = { url = p.url }
    elseif p.url:find("/gallery/") then
        p.gallery_link = true
    elseif p.url:find("v%.redd%.it") then
        p.video = true
    end
    -- a 640px preview thumbnail is good enough as the post image
    if not p.image and p.thumb and p.thumb:find("width=640") then p.image = { url = p.thumb } end
    return p
end

local function rssEntries(xml)
    local out = {}
    for e in xml:gmatch("<entry>(.-)</entry>") do out[#out + 1] = e end
    return out
end

-- ---------------------------------------------------------------- API normalisation
local function pickRes(list, want)
    -- smallest resolution at least `want` wide, else the largest
    local best
    for _, r in ipairs(list or {}) do
        local w = tonumber(r.width or r.x) or 0
        if w >= want and (not best or w < (tonumber(best.width or best.x) or 0)) then best = r end
    end
    if not best then
        for _, r in ipairs(list or {}) do
            if not best or (tonumber(r.width or r.x) or 0) > (tonumber(best.width or best.x) or 0) then best = r end
        end
    end
    return best
end

local function apiPost(d)
    local p = { kind = "api" }
    p.id, p.name, p.title = d.id, d.name, T.unescape(d.title or "")
    p.sub, p.author = d.subreddit or "", d.author or "[deleted]"
    p.score, p.ncom = tonumber(d.score) or 0, tonumber(d.num_comments) or 0
    p.created = tonumber(d.created_utc)
    p.url, p.domain, p.is_self = d.url or "", d.domain or "", d.is_self and true or false
    p.md = d.selftext or ""
    p.flair = d.link_flair_text and d.link_flair_text ~= "" and d.link_flair_text or nil
    p.flair_bg = d.link_flair_background_color
    p.nsfw, p.spoiler, p.sticky, p.locked = d.over_18, d.spoiler, d.stickied, d.locked
    p.likes, p.saved = d.likes, d.saved
    p.permalink = "https://www.reddit.com" .. (d.permalink or "")
    p.ratio = d.upvote_ratio
    local src = d
    if d.crosspost_parent_list and d.crosspost_parent_list[1] then
        src = d.crosspost_parent_list[1]
        p.xpost = src.subreddit
        if p.md == "" then p.md = src.selftext or "" end
    end
    local pre = src.preview and src.preview.images and src.preview.images[1]
    if pre then
        local all = {}
        for _, r in ipairs(pre.resolutions or {}) do all[#all + 1] = r end
        if pre.source then all[#all + 1] = pre.source end
        local t = pickRes(all, 216)
        if t then p.thumb = t.url end
        local big = pickRes(all, 1000)
        if big then p.image = { url = big.url, w = tonumber(big.width), h = tonumber(big.height) } end
    end
    if not p.thumb and type(d.thumbnail) == "string" and d.thumbnail:find("^https?://") then p.thumb = d.thumbnail end
    -- galleries
    local gd, mm = src.gallery_data, src.media_metadata
    if gd and mm and gd.items then
        p.gallery = {}
        for _, it in ipairs(gd.items) do
            local m = mm[it.media_id]
            if m and m.status == "valid" then
                local all = {}
                for _, r in ipairs(m.p or {}) do all[#all + 1] = r end
                if m.s and m.s.u then all[#all + 1] = m.s end
                local b = pickRes(all, 1000)
                if b and b.u then
                    p.gallery[#p.gallery + 1] = { url = b.u, w = tonumber(b.x), h = tonumber(b.y), caption = it.caption }
                end
            end
        end
        if #p.gallery == 0 then p.gallery = nil
        else
            p.image = p.image or p.gallery[1]
            if not p.thumb then
                local m = mm[gd.items[1].media_id]
                local t = m and pickRes(m.p, 216)
                if t then p.thumb = t.u end
            end
        end
    end
    p.video = src.is_video or (p.domain == "v.redd.it") or (src.media and src.media.reddit_video ~= nil) or nil
    if d.post_hint == "image" or p.url:find("^https?://i%.redd%.it/") then p.is_image = true end
    return p
end
A.apiPost = apiPost

-- ---------------------------------------------------------------- listings
-- feed = { path = "" | "/r/kobo" | "/r/a+b" | "/user/x/submitted" | "/user/x/saved" | "/search", q=, sort=, t= }
-- returns { posts = {...}, after = cursor|nil }
function A.listing(feed, after, force)
    local sort = feed.sort or "hot"
    if A.isApi() then
        local path, params = feed.path or "", { limit = 25, after = after, t = (sort == "top" or feed.q) and feed.t or nil }
        if feed.q then
            path = (feed.path or "") .. "/search"
            params.q, params.sort = feed.q, (sort == "hot" and "relevance" or sort)
            if feed.path and feed.path ~= "" then params.restrict_sr = "on" end
        elseif feed.user then
            params.sort = sort
        else
            path = path .. "/" .. sort
        end
        local data, err, wait = A.api("GET", path, params)
        if not data then return nil, err, wait end
        local out = { posts = {} }
        for _, ch in ipairs(data.data and data.data.children or {}) do
            if ch.kind == "t3" and ch.data then out.posts[#out.posts + 1] = apiPost(ch.data) end
        end
        out.after = data.data and data.data.after
        return out
    end
    -- RSS
    local url
    if feed.q then
        url = "https://www.reddit.com" .. (feed.path or "") .. "/search.rss?" .. query{ q = feed.q, restrict_sr = (feed.path and feed.path ~= "") and "on" or nil, sort = (sort == "hot" and "relevance" or sort), limit = 25, after = after }
    elseif feed.user then
        url = "https://www.reddit.com" .. feed.path .. "/.rss?" .. query{ sort = sort, limit = 25, after = after }
    else
        url = "https://www.reddit.com" .. (feed.path or "") .. "/" .. sort .. "/.rss?" .. query{ limit = 25, after = after, t = sort == "top" and feed.t or nil }
    end
    local xml, err, wait = A.rss(url, force)
    if not xml then return nil, err, wait end
    local out = { posts = {} }
    for _, e in ipairs(rssEntries(xml)) do
        if (xmlField(e, "id") or ""):find("^t3_") then out.posts[#out.posts + 1] = rssPost(e) end
    end
    if #out.posts >= 20 then out.after = out.posts[#out.posts].name end
    return out
end

-- ---------------------------------------------------------------- comments
-- flatten an API comment tree into rows { kind="c"|"more", depth, ... }
local function flatten(children, depth, out, op)
    for _, ch in ipairs(children or {}) do
        local d = ch.data or {}
        if ch.kind == "t1" then
            out[#out + 1] = {
                kind = "c", id = d.id, name = d.name, parent = d.parent_id, depth = depth,
                author = d.author or "[deleted]", score = tonumber(d.score) or 0, created = tonumber(d.created_utc),
                md = d.body or "", op = (d.author == op), mod = (d.distinguished == "moderator"),
                likes = d.likes, saved = d.saved, sticky = d.stickied, hidden_score = d.score_hidden,
                flair = d.author_flair_text and d.author_flair_text ~= "" and d.author_flair_text or nil,
                edited = d.edited and d.edited ~= false or nil, collapsed = d.collapsed,
            }
            if type(d.replies) == "table" and d.replies.data then
                flatten(d.replies.data.children, depth + 1, out, op)
            end
        elseif ch.kind == "more" then
            local n = tonumber(d.count) or 0
            if n > 0 or (d.children and #d.children > 0) then
                out[#out + 1] = { kind = "more", depth = depth, count = n, children = d.children or {}, parent = d.parent_id, id = d.id }
            elseif d.id == "_" then
                out[#out + 1] = { kind = "continue", depth = depth, parent = d.parent_id }
            end
        end
    end
    return out
end

-- returns post (full), comments (flat list)
function A.comments(post, sort, force)
    if A.isApi() then
        local data, err, wait = A.api("GET", "/comments/" .. post.id, { sort = sort or "confidence", limit = 200, depth = 8 })
        if not data then return nil, err, wait end
        local p = post
        local pl = data[1] and data[1].data and data[1].data.children and data[1].data.children[1]
        if pl and pl.data then p = apiPost(pl.data) end
        local cl = data[2] and data[2].data and data[2].data.children
        return p, flatten(cl, 0, {}, p.author)
    end
    local base = post.permalink ~= "" and post.permalink or ("https://www.reddit.com/comments/" .. post.id .. "/")
    base = base:gsub("/?$", "/")
    local xml, err, wait = A.rss(base .. ".rss?" .. query{ limit = 100, sort = sort }, force)
    if not xml then return nil, err, wait end
    local list, p = {}, post
    for _, e in ipairs(rssEntries(xml)) do
        local id = xmlField(e, "id") or ""
        if id:find("^t3_") then
            local fresh = rssPost(e)
            for k, v in pairs(fresh) do if p[k] == nil or k == "html" then p[k] = v end end
        elseif id:find("^t1_") then
            local html = T.unescape(xmlField(e, "content") or "")
            local author = (xmlField(e, "name") or ""):gsub("^/u/", "")
            list[#list + 1] = {
                kind = "c", id = id:gsub("^t1_", ""), name = id, depth = 0, author = author,
                created = iso2epoch(xmlField(e, "updated")), html = html:match('<!%-%- SC_OFF %-%->(.-)<!%-%- SC_ON %-%->') or html,
                op = author == p.author,
            }
        end
    end
    return p, list
end

-- load the comments hidden behind a "more" row; returns flat rows with absolute depth
function A.moreChildren(post, more, sort)
    local ids = {}
    for i = 1, math.min(#more.children, 100) do ids[i] = more.children[i] end
    if #ids == 0 then return {} end
    local data, err, wait = A.api("GET", "/api/morechildren", { link_id = post.name, children = table.concat(ids, ","), sort = sort or "confidence", api_type = "json", limit_children = "false" })
    if not data then return nil, err, wait end
    local things = data.json and data.json.data and data.json.data.things or {}
    -- rebuild a tree from the flat list (parents come before children)
    local depth_of = { [more.parent] = more.depth - 1 }
    local out = {}
    for _, th in ipairs(things) do
        local d = th.data or {}
        local dep = (depth_of[d.parent_id] or (more.depth - 1)) + 1
        if th.kind == "t1" then
            depth_of[d.name] = dep
            d.replies = nil
            local rows = flatten({ th }, dep, {}, post.author)
            for _, r in ipairs(rows) do out[#out + 1] = r end
        elseif th.kind == "more" then
            local rows = flatten({ th }, dep, {}, post.author)
            for _, r in ipairs(rows) do out[#out + 1] = r end
        end
    end
    return out
end

-- ---------------------------------------------------------------- actions (signed in)
function A.vote(name, dir) return A.api("POST", "/api/vote", { id = name, dir = tostring(dir) }) end
function A.setSaved(name, on) return A.api("POST", on and "/api/save" or "/api/unsave", { id = name }) end
function A.reply(parent_name, text)
    local data, err, wait = A.api("POST", "/api/comment", { thing_id = parent_name, text = text })
    if not data then return nil, err, wait end
    local th = data.json and data.json.data and data.json.data.things and data.json.data.things[1]
    if not th or not th.data then return nil, "Reddit did not return the new comment" end
    local d = th.data
    return { kind = "c", id = d.id, name = d.name, parent = d.parent_id, author = d.author or A.cfg.username,
        score = tonumber(d.score) or 1, created = tonumber(d.created_utc) or now(), md = d.body or text, likes = true }
end
function A.subscribe(sub, on) return A.api("POST", "/api/subscribe", { action = on and "sub" or "unsub", sr_name = sub }) end
function A.me()
    local d, err = A.api("GET", "/api/v1/me")
    if not d then return nil, err end
    return d
end
function A.subscriptions()
    local subs, after = {}, nil
    for _ = 1, 5 do
        local d, err, wait = A.api("GET", "/subreddits/mine/subscriber", { limit = 100, after = after })
        if not d then if #subs > 0 then break end return nil, err, wait end
        for _, ch in ipairs(d.data and d.data.children or {}) do
            local s = ch.data or {}
            subs[#subs + 1] = { name = s.display_name, title = s.title, subs = s.subscribers }
        end
        after = d.data and d.data.after
        if not after then break end
    end
    table.sort(subs, function(a, b) return a.name:lower() < b.name:lower() end)
    return subs
end
function A.searchSubs(q)
    if A.isApi() then
        local d, err, wait = A.api("GET", "/subreddits/search", { q = q, limit = 30 })
        if not d then return nil, err, wait end
        local out = {}
        for _, ch in ipairs(d.data and d.data.children or {}) do
            local s = ch.data or {}
            out[#out + 1] = { name = s.display_name, title = T.unescape(s.title or ""), subs = s.subscribers, nsfw = s.over18 }
        end
        return out
    end
    local xml, err, wait = A.rss("https://www.reddit.com/subreddits/search.rss?" .. query{ q = q, limit = 30 })
    if not xml then return nil, err, wait end
    local out = {}
    for _, e in ipairs(rssEntries(xml)) do
        local link = e:match('<link href="([^"]+)"') or ""
        local name = link:match("/r/([^/]+)")
        if name then out[#out + 1] = { name = name, title = T.unescape(xmlField(e, "title") or "") } end
    end
    return out
end
function A.inbox()
    local d, err, wait = A.api("GET", "/message/inbox", { limit = 50 })
    if not d then return nil, err, wait end
    local out = {}
    for _, ch in ipairs(d.data and d.data.children or {}) do
        local m = ch.data or {}
        out[#out + 1] = { kind = ch.kind, name = m.name, author = m.author or "reddit", subject = m.subject or "",
            body = m.body or "", new = m.new, created = tonumber(m.created_utc), context = m.context,
            sub = m.subreddit, link_title = m.link_title }
    end
    return out
end
function A.markRead(name) return A.api("POST", "/api/read_message", { id = name }) end
-- fetch one post by id (for inbox links)
function A.postById(id)
    if A.isApi() then
        local d, err, wait = A.api("GET", "/by_id/t3_" .. id)
        if not d then return nil, err, wait end
        local ch = d.data and d.data.children and d.data.children[1]
        if ch and ch.data then return apiPost(ch.data) end
        return nil, "post not found"
    end
    return { kind = "rss", id = id, name = "t3_" .. id, title = "", sub = "", author = "", permalink = "https://www.reddit.com/comments/" .. id .. "/", url = "", html = "", is_self = true }
end

function A.clearCache()
    for f in lfs.dir(A.cache_dir) do
        if f:find("%.xml$") then os.remove(A.cache_dir .. "/" .. f) end
    end
end

A.logger = logger
A.ffiutil = ffiutil
return A
