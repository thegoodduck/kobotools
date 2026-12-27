-- kt_oldreddit network: old.reddit.com with your own session cookie.
--   Sign-in door 1: cookies.txt dropped in .kobotools/oldreddit/ by tools/kobo-cookies.py (or any
--                   Netscape cookies.txt / "name=value; name2=value2" line) -> imported + deleted.
--   Sign-in door 2: username/password through old.reddit's own login form endpoint (/api/login).
-- Cookies are only ever sent to *.reddit.com. Every call returns result or nil, err. Never throws.
local N = { BASE = "https://old.reddit.com" }
local UA = "Mozilla/5.0 (compatible; kobotools-oldreddit/1.0; KOReader on a Kobo e-reader)"

function N.init(st, dir)
    N.st, N.dir = st, dir
    N.cookies = st:readSetting("cookies") or {}
    N.modhash = st:readSetting("modhash")
    N.user = st:readSetting("user")
end
function N.save()
    N.st:saveSetting("cookies", N.cookies)
    N.st:saveSetting("modhash", N.modhash)
    N.st:saveSetting("user", N.user)
    N.st:flush()
end
function N.hasCookie() return N.cookies.reddit_session ~= nil end
function N.signOut()
    N.cookies, N.modhash, N.user = {}, nil, nil
    N.save()
end

local function enc(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end
N.enc = enc
local function form(t)
    local parts = {}
    for k, v in pairs(t) do parts[#parts + 1] = enc(k) .. "=" .. enc(v) end
    return table.concat(parts, "&")
end

-- ---------------------------------------------------------------- cookies
-- returns number of reddit cookies imported (file is deleted after a successful import)
function N.importCookieFile()
    local path = N.dir .. "/cookies.txt"
    local f = io.open(path, "r")
    if not f then return 0 end
    local data = f:read("*a")
    f:close()
    local got = {}
    for line in data:gmatch("[^\r\n]+") do
        local fields = {}
        for x in (line .. "\t"):gmatch("([^\t]*)\t") do fields[#fields + 1] = x end
        if #fields >= 7 and fields[1]:find("reddit%.com$") then
            got[fields[6]] = fields[7]
        elseif not line:find("^#") and line:find("=") then
            for k, v in line:gmatch("([%w_%.%-]+)=([^;]*)") do got[k] = v:gsub("^%s+", ""):gsub("%s+$", "") end
        end
    end
    local n = 0
    for k, v in pairs(got) do
        if v ~= "" then N.cookies[k] = v; n = n + 1 end
    end
    if n > 0 then
        N.modhash = nil
        N.save()
        os.remove(path)
    end
    return n
end

local SKIP = { expires = true, path = true, domain = true, ["max-age"] = true, samesite = true, secure = true, httponly = true }
local function storeSetCookie(sc)
    if type(sc) ~= "string" then return end
    for k, v in ("," .. sc):gmatch(",%s*([%w_%.%-]+)=([^;,]*)") do
        if not SKIP[k:lower()] then
            if v == "" or v == "deleted" then N.cookies[k] = nil else N.cookies[k] = v end
        end
    end
end
local function cookieHeader()
    local parts = {}
    for k, v in pairs(N.cookies) do parts[#parts + 1] = k .. "=" .. v end
    table.sort(parts)
    return table.concat(parts, "; ")
end

-- failed requests go to KOReader's log (crash.log) so they can be read over the link; never the
-- cookies or query strings (preview URLs carry signatures)
function N.log(what, url, code, body)
    local note = ""
    if type(body) == "string" then
        if body:find("blocked by network security", 1, true) then note = " (bot filter page)"
        elseif body:find("<title>", 1, true) then note = " (" .. (body:match("<title>([^<]*)") or ""):sub(1, 60) .. ")" end
    end
    require("logger").warn("kt_oldreddit", what, (tostring(url):gsub("%?.*$", "")), tostring(code) .. note)
end

-- ---------------------------------------------------------------- HTTP
-- returns body, code, headers, final_url   or nil, err
function N.http(method, url, body, extra, max_bytes)
    local ok, a, b, c, d = pcall(function()
        local socketutil = require("socketutil")
        local ltn12 = require("ltn12")
        for _hop = 1, 6 do
            local host = url:match("^https?://([^/:]+)") or ""
            local to_reddit = host == "reddit.com" or host:find("%.reddit%.com$") ~= nil
            local hdrs = { ["User-Agent"] = UA, ["Accept-Encoding"] = "identity", ["Accept-Language"] = "en" }
            if to_reddit and next(N.cookies) then hdrs["Cookie"] = cookieHeader() end
            for k, v in pairs(extra or {}) do hdrs[k] = v end
            if body then
                hdrs["Content-Type"] = "application/x-www-form-urlencoded"
                hdrs["Content-Length"] = tostring(#body)
            end
            local sink = {}
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            socketutil:set_timeout(15, 60)
            local req = { url = url, method = method, headers = hdrs, sink = socketutil.table_sink(sink), redirect = false }
            if body then req.source = ltn12.source.string(body) end
            local r, code, rh = http.request(req)
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(code) end
            rh = rh or {}
            if to_reddit then storeSetCookie(rh["set-cookie"]) end
            if method == "GET" and type(code) == "number" and code >= 301 and code <= 308 and rh.location then
                local loc = rh.location
                if loc:find("^//") then loc = "https:" .. loc
                elseif loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc end
                if loc:find("reddit%.com/login") then return nil, "login" end
                url = loc
            else
                local s = table.concat(sink)
                if max_bytes and #s > max_bytes then return nil, "too large" end
                return s, code, rh, url
            end
        end
        return nil, "too many redirects"
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(a)
    end
    return a, b, c, d
end

local NEED_LOGIN = "Reddit wants you signed in.\nImport cookies from the PC (tools/kobo-cookies.py) or sign in under Account."

-- GET an old.reddit page; returns html or nil, err
local MOCK = os.getenv("KTOR_MOCK") -- desktop harness only: answer pages from fixture files
if MOCK == "" then MOCK = nil end
function N.page(path)
    if MOCK then
        local f = io.open(MOCK .. "/" .. (path:find("/comments/") and "comments" or (path:find("/message/") and "inbox" or "listing")) .. ".html", "rb")
        if not f then return nil, "mock: no fixture" end
        local h = f:read("*a"); f:close()
        N.user, N.modhash = "kobo_tester", "mock"
        return h
    end
    local url = path:find("^https?://") and path or (N.BASE .. path)
    local html, code = N.http("GET", url)
    -- Reddit's bot protection sometimes refuses a request that comes right after others: retry once
    if html and (code == 403 or code == 429 or code == 503) then
        N.log("page", url, code, html)
        local socket = require("socket")
        socket.sleep(code == 429 and 4 or 2)
        html, code = N.http("GET", url)
    end
    if not html then N.log("page", url, code); return nil, code == "login" and NEED_LOGIN or code end
    if code == 403 or code == 429 or code == 503 then
        N.log("page", url, code, html)
        local why = html:find("blocked by network security", 1, true) and " — Reddit's bot filter blocked it; wait a minute and try again" or ""
        return nil, "Reddit refused the request (HTTP " .. code .. ")" .. why .. "." .. (N.hasCookie() and "" or "\n" .. NEED_LOGIN)
    end
    if code ~= 200 then return nil, "HTTP " .. tostring(code) end
    local P = require("ktor_html")
    local s = P.session(html)
    if s.user then
        if s.user ~= N.user or s.modhash ~= N.modhash then N.user, N.modhash = s.user, s.modhash; N.save() end
    elseif N.user then
        N.user = nil; N.save()
    end
    N.mail = s.mail
    return html
end

-- ---------------------------------------------------------------- login (door 2)
function N.login(user, pass)
    local body = form{ op = "login", user = user, passwd = pass, rem = "yes", api_type = "json" }
    local s, code = N.http("POST", N.BASE .. "/api/login/" .. enc(user), body)
    if not s then return nil, code end
    local okj, data = pcall(require("rapidjson").decode, s)
    if not okj or type(data) ~= "table" or type(data.json) ~= "table" then
        return nil, "Reddit did not accept the sign-in (HTTP " .. tostring(code) .. ").\nUse cookie import from the PC instead."
    end
    local errs = data.json.errors
    if type(errs) == "table" and #errs > 0 then
        local e = errs[1]
        return nil, "Reddit: " .. tostring(type(e) == "table" and (e[2] or e[1]) or e)
    end
    local d = data.json.data or {}
    if d.cookie and not N.cookies.reddit_session then N.cookies.reddit_session = enc(d.cookie) end
    N.modhash = d.modhash or N.modhash
    N.save()
    local html, err = N.page("/")
    if not html then return nil, err end
    if not N.user then return nil, "Signed in, but old.reddit still shows you as logged out." end
    return N.user
end

-- ---------------------------------------------------------------- actions (need modhash)
function N.post(path, params)
    if MOCK then return {} end
    if not N.modhash then
        local _, err = N.page("/")
        if not N.modhash then return nil, err or NEED_LOGIN end
    end
    params.uh = N.modhash
    local s, code = N.http("POST", N.BASE .. path, form(params), { ["X-Modhash"] = N.modhash })
    if not s then return nil, code end
    if code ~= 200 then return nil, "HTTP " .. tostring(code) end
    local okj, data = pcall(require("rapidjson").decode, s)
    if okj and type(data) == "table" and type(data.json) == "table" and type(data.json.errors) == "table"
            and #data.json.errors > 0 then
        local e = data.json.errors[1]
        return nil, "Reddit: " .. tostring(type(e) == "table" and (e[2] or e[1]) or e)
    end
    return okj and data or {}
end
function N.vote(name, dir) return N.post("/api/vote", { id = name, dir = tostring(dir), rank = "1" }) end
function N.reply(name, text) return N.post("/api/comment", { thing_id = name, text = text, api_type = "json" }) end
function N.save_(name, on) return N.post(on and "/api/save" or "/api/unsave", { id = name }) end

-- image bytes (any host; reddit cookies are not sent to i.redd.it/preview.redd.it)
function N.image(url)
    if MOCK then
        local f = io.open(MOCK .. "/img.jpg", "rb")
        if not f then return nil, "mock: no fixture" end
        local b = f:read("*a"); f:close()
        return b
    end
    local s, code = N.http("GET", url, nil, nil, 12 * 1024 * 1024)
    if not s then N.log("image", url, code); return nil, code end
    if code ~= 200 then N.log("image", url, code, s); return nil, "HTTP " .. tostring(code) end
    return s
end

-- ---------------------------------------------------------------- background
-- Run fn in a forked child so the UI never waits for the network. fn returns a string; cb(string or
-- nil) runs in the app when it's there. Returns a cancel function. The child never saves settings.
function N.background(fn, cb)
    local ffiutil = require("ffi/util")
    local UIManager = require("ui/uimanager")
    local pid, fd = ffiutil.runInSubProcess(function(_, wfd)
        N.save = function() end
        local ok, res = pcall(fn)
        ffiutil.writeToFD(wfd, ok and type(res) == "string" and res or "", true)
    end, true)
    if not pid then cb(nil); return function() end end
    local cancelled, waited, poll = false, 0, nil
    local function reap()
        if not ffiutil.isSubProcessDone(pid) then UIManager:scheduleIn(2, reap) end
    end
    function poll()
        waited = waited + 0.3
        local size = ffiutil.getNonBlockingReadSize(fd)
        local dead = (size == nil or size == 0) and ffiutil.isSubProcessDone(pid)
        if cancelled or waited > 90 then
            ffiutil.terminateSubProcess(pid)
            ffiutil.readAllFromFD(fd)
            reap()
            if not cancelled then cb(nil) end
        elseif dead or (size and size > 0) then
            local data = ffiutil.readAllFromFD(fd) -- (the child writes everything at once, then exits)
            if not dead then reap() end
            cb(data ~= "" and data or nil)
        else
            UIManager:scheduleIn(0.3, poll)
        end
    end
    UIManager:scheduleIn(0.3, poll)
    return function() cancelled = true end
end

return N
