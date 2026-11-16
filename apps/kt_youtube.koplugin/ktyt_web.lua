-- kt_youtube keyless web data: YouTube's public pages embed their content as JSON (ytInitialData), so
-- search, channel video/Shorts tabs and @handle lookups work without an API key or quota.
-- Pages are ~1.3 MB (~200 KB gzipped); parsing is meant to run in a ktyt_net worker process.
local rapidjson = require("rapidjson")
local A = require("ktyt_api")

local W = {}
local UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
local BASE = "https://www.youtube.com"

local function page(url)
    local headers = { ["User-Agent"] = UA, ["Accept-Language"] = "en-US,en;q=0.9", ["Accept-Encoding"] = "gzip" }
    local body, code = A.http("GET", url, headers, nil, { 10, 30 })
    if body and code == 200 and not body:find("var ytInitialData", 1, true) and body:find("consent", 1, true) then
        -- EU consent interstitial: answer it with the "reject all" consent cookie and retry once
        headers.Cookie = "SOCS=CAI"
        body, code = A.http("GET", url, headers, nil, { 10, 30 })
    end
    if not body then return nil, "network error: " .. tostring(code) end
    if code ~= 200 then return nil, "HTTP " .. tostring(code) end
    local s = body:find("var ytInitialData = ", 1, true)
    if not s then return nil, "unexpected page from YouTube" end
    s = s + #"var ytInitialData = "
    local e = body:find(";</script>", s, true)
    if not e then return nil, "unexpected page from YouTube" end
    local json = body:sub(s, e - 1)
    local ok, d = pcall(rapidjson.decode, json)
    if not ok or type(d) ~= "table" then return nil, "could not read YouTube's page" end
    return d, json
end
W.page = page

local function T(v) return type(v) == "table" and v or nil end
local function text(o)
    o = T(o)
    if not o then return "" end
    if type(o.simpleText) == "string" then return o.simpleText end
    if type(o.content) == "string" then return o.content end
    if T(o.runs) then
        local p = {}
        for _, r in ipairs(o.runs) do if type(r) == "table" and type(r.text) == "string" then p[#p + 1] = r.text end end
        return table.concat(p)
    end
    return ""
end
local function dig(o, ...)
    for _, k in ipairs({ ... }) do
        o = T(o) and o[k] or nil
        if o == nil then return nil end
    end
    return o
end

-- "1:02:03" -> 3723
local function clock(s)
    if type(s) ~= "string" or not s:find("^%s*%d+:%d") then return nil end
    local n = 0
    for x in s:gmatch("%d+") do n = n * 60 + tonumber(x) end
    return n
end
-- "5,008,401 views" / "1.5M views" / "17M" -> number
local function count(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub(",", "")
    local v, u = s:match("([%d%.]+)%s*([KMBkmb]?)")
    v = tonumber(v)
    if not v then return nil end
    u = u:upper()
    return math.floor(v * (u == "K" and 1e3 or u == "M" and 1e6 or u == "B" and 1e9 or 1))
end
W.count = count
-- "3 days ago" / "9h ago" / "Streamed 2y ago" -> unix time (approximate)
local UNITS = { s = 1, second = 1, min = 60, minute = 60, m = 60, h = 3600, hour = 3600, d = 86400, day = 86400,
    w = 604800, week = 604800, mo = 2592000, month = 2592000, y = 31536000, year = 31536000 }
local function ago(s)
    if type(s) ~= "string" then return nil end
    local n, u = s:match("(%d+)%s*(%a+)")
    if not n then return nil end
    u = u:lower():gsub("s$", "")
    local sec = UNITS[u] or (u:sub(1, 2) == "mo" and UNITS.mo) or UNITS[u:sub(1, 1)]
    if not sec then return nil end
    return os.time() - tonumber(n) * sec
end

-- collect renderers anywhere in the tree (depth-limited, iterative)
local KEYS = { videoRenderer = true, shortsLockupViewModel = true, reelItemRenderer = true,
    lockupViewModel = true, channelRenderer = true, gridVideoRenderer = true }
local function collect(root)
    local out, stack = {}, { root }
    local n = 0
    while #stack > 0 do
        local o = table.remove(stack)
        n = n + 1
        if n > 400000 then break end
        for k, v in pairs(o) do
            if type(v) == "table" then
                if KEYS[k] then out[#out + 1] = { k, v } else stack[#stack + 1] = v end
            end
        end
    end
    return out
end

local function fromVideoRenderer(v)
    local id = v.videoId
    if type(id) ~= "string" then return nil end
    local owner = dig(v, "ownerText", "runs", 1) or dig(v, "shortBylineText", "runs", 1) or {}
    local cid = dig(owner, "navigationEndpoint", "browseEndpoint", "browseId")
    local url = dig(v, "navigationEndpoint", "commandMetadata", "webCommandMetadata", "url") or ""
    local dur = clock(text(v.lengthText))
    return { id = id, title = text(v.title), channel = type(owner.text) == "string" and owner.text or "",
        channel_id = type(cid) == "string" and cid or nil, duration = dur, views = count(text(v.viewCountText)),
        published = ago(text(v.publishedTimeText)), short = type(url) == "string" and url:find("/shorts/", 1, true) ~= nil,
        live = dur == nil }
end
local function fromShortsLockup(v)
    local id = dig(v, "onTap", "innertubeCommand", "reelWatchEndpoint", "videoId")
    if type(id) ~= "string" then return nil end
    local title = text(dig(v, "overlayMetadata", "primaryText"))
    if title == "" and type(v.accessibilityText) == "string" then title = v.accessibilityText:match("^(.-), [%d%.,]+%s*%a* views") or v.accessibilityText end
    return { id = id, title = title, channel = "", views = count(text(dig(v, "overlayMetadata", "secondaryText"))), short = true }
end
local function fromReel(v)
    if type(v.videoId) ~= "string" then return nil end
    return { id = v.videoId, title = text(v.headline), channel = "", views = count(text(v.viewCountText)), short = true }
end
local function fromLockup(v, channel, cid)
    if v.contentType ~= "LOCKUP_CONTENT_TYPE_VIDEO" or type(v.contentId) ~= "string" then return nil end
    local md = dig(v, "metadata", "lockupMetadataViewModel")
    local it = { id = v.contentId, title = text(dig(md, "title")), channel = channel or "", channel_id = cid }
    for _, row in ipairs(T(dig(md, "metadata", "contentMetadataViewModel", "metadataRows")) or {}) do
        for _, part in ipairs(T(row.metadataParts) or {}) do
            local t = text(part.text)
            local label = type(part.accessibilityLabel) == "string" and part.accessibilityLabel or t
            if label:find("view") then it.views = count(t)
            elseif label:find("ago") then it.published = ago(label) end
        end
    end
    for _, ov in ipairs(T(dig(v, "contentImage", "thumbnailViewModel", "overlays")) or {}) do
        for _, b in ipairs(T(dig(ov, "thumbnailBottomOverlayViewModel", "badges")) or {}) do
            local d = clock(dig(b, "thumbnailBadgeViewModel", "text"))
            if d then it.duration = d end
        end
    end
    if not it.duration then it.live = true end
    return it
end

local function items(d, channel, cid)
    local out, seen = {}, {}
    local found = collect(d)
    for _, kv in ipairs(found) do
        local k, v = kv[1], kv[2]
        local it
        if k == "videoRenderer" or k == "gridVideoRenderer" then it = fromVideoRenderer(v)
        elseif k == "shortsLockupViewModel" then it = fromShortsLockup(v)
        elseif k == "reelItemRenderer" then it = fromReel(v)
        elseif k == "lockupViewModel" then it = fromLockup(v, channel, cid) end
        if it and it.id and not seen[it.id] and it.title ~= "" and not it.live then
            seen[it.id] = true
            if channel and (it.channel or "") == "" then it.channel = channel end
            if cid and not it.channel_id then it.channel_id = cid end
            out[#out + 1] = it
        end
    end
    return out
end

-- The tree walk loses page order (Lua tables are unordered), which matters for search relevance:
-- re-rank by where each id first appears in the raw JSON text.
local function ordered(list, json)
    if not json then return list end
    local pos = {}
    for _, it in ipairs(list) do pos[it.id] = json:find('"' .. it.id .. '"', 1, true) or math.huge end
    table.sort(list, function(a, b) return pos[a.id] < pos[b.id] end)
    return list
end
local function pageOrdered(url, channel, cid)
    local d, json = page(url)
    if not d then return nil, json end
    return ordered(items(d, channel, cid), json), d
end

-- query -> items. opts.shorts: Shorts results only.
function W.search(q, opts)
    opts = opts or {}
    local url = BASE .. "/results?hl=en&search_query=" .. A.urlencode(q .. (opts.shorts and " #shorts" or ""))
    if not opts.shorts then url = url .. "&sp=EgIQAQ%253D%253D" end -- type: video
    local list, d = pageOrdered(url)
    if not list then return nil, d end
    local out = {}
    for _, it in ipairs(list) do
        if (opts.shorts and (it.short or (it.duration and it.duration <= 60))) or (not opts.shorts and not it.short) then
            if opts.shorts then it.short = true end
            out[#out + 1] = it
        end
    end
    return out
end

function W.searchChannels(q)
    local d, err = page(BASE .. "/results?hl=en&search_query=" .. A.urlencode(q) .. "&sp=EgIQAg%253D%253D")
    if not d then return nil, err end
    local out = {}
    for _, kv in ipairs(collect(d)) do
        if kv[1] == "channelRenderer" then
            local v = kv[2]
            if type(v.channelId) == "string" then
                out[#out + 1] = { id = v.channelId, name = text(v.title), desc = text(v.descriptionSnippet),
                    subs = text(v.videoCountText) ~= "" and text(v.videoCountText) or text(v.subscriberCountText) }
            end
        end
    end
    return out
end

-- channel page tab ("videos" | "shorts") for "@handle" or a UC… id -> items, channel {id, name}
function W.channel(ref, tab)
    local path = ref:find("^UC") and ("/channel/" .. ref) or ("/" .. (ref:find("^@") and ref or ("@" .. ref)))
    local d, json = page(BASE .. path .. "/" .. (tab or "videos") .. "?hl=en")
    if not d then return nil, json end
    local md = dig(d, "metadata", "channelMetadataRenderer") or {}
    local cid = type(md.externalId) == "string" and md.externalId or (ref:find("^UC") and ref or nil)
    local name = type(md.title) == "string" and md.title or nil
    local list = ordered(items(d, name, cid), json)
    -- a channel without a Shorts tab serves its home page instead: keep real Shorts only
    local out = {}
    for _, it in ipairs(list) do
        if tab == "shorts" then
            if it.short then out[#out + 1] = it end
        elseif not it.short then out[#out + 1] = it end
    end
    return out, { id = cid, name = name }
end

-- "@handle" -> { id, name }
function W.resolveHandle(handle)
    local _, ch = W.channel(handle, "videos")
    if type(ch) == "table" and ch.id then return ch end
    return nil, type(ch) == "string" and ch or "channel not found"
end

-- oEmbed: title + channel of one video (keyless, tiny). nil if embedding is disabled / not found.
function W.oembed(id)
    local body, code = A.http("GET", BASE .. "/oembed?format=json&url=" .. A.urlencode("https://www.youtube.com/watch?v=" .. id), nil, nil, { 6, 10 })
    if not body or code ~= 200 then return nil, code end
    local d = A.decodeJSON(body)
    if not d then return nil end
    return { id = id, title = d.title or "", channel = d.author_name or "" }
end

return W
