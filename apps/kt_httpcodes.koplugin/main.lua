-- HTTP Codes: HTTP status codes and common headers explained
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.httpcodes = function(on_close)
    local K = require("ktkit")
    local codes = {
        { "100 Continue", "Server received headers; client should send the body." },
        { "101 Switching Protocols", "Upgrading, e.g. to WebSocket." },
        { "200 OK", "Success." }, { "201 Created", "Resource created (usually after POST)." },
        { "202 Accepted", "Accepted for processing, not finished." }, { "204 No Content", "Success, no body." },
        { "206 Partial Content", "Range request served." },
        { "301 Moved Permanently", "Use the new URL in Location from now on." }, { "302 Found", "Temporary redirect." },
        { "303 See Other", "Fetch Location with GET." }, { "304 Not Modified", "Cached copy is still valid." },
        { "307 Temporary Redirect", "Redirect keeping method and body." }, { "308 Permanent Redirect", "Permanent, keeps method." },
        { "400 Bad Request", "Malformed request." }, { "401 Unauthorized", "Authentication needed." },
        { "403 Forbidden", "Authenticated but not allowed." }, { "404 Not Found", "No such resource." },
        { "405 Method Not Allowed", "Wrong HTTP verb." }, { "408 Request Timeout", "Client took too long." },
        { "409 Conflict", "State conflict, e.g. edit clash." }, { "410 Gone", "Removed for good." },
        { "413 Content Too Large", "Body too big." }, { "415 Unsupported Media Type", "Wrong Content-Type." },
        { "418 I'm a teapot", "April-fools RFC 2324." }, { "422 Unprocessable Content", "Valid syntax, invalid data." },
        { "429 Too Many Requests", "Rate limited; see Retry-After." }, { "451 Unavailable For Legal Reasons", "Censored / legal block." },
        { "500 Internal Server Error", "Generic server failure." }, { "501 Not Implemented", "Server lacks the feature." },
        { "502 Bad Gateway", "Upstream gave a bad answer." }, { "503 Service Unavailable", "Overloaded or down." },
        { "504 Gateway Timeout", "Upstream timed out." }, { "505 HTTP Version Not Supported", "" },
    }
    local headers = {
        { "Content-Type", "Media type of the body, e.g. text/html; charset=utf-8" },
        { "Cache-Control", "Caching rules: no-store, max-age=3600, private…" },
        { "Location", "Target of a redirect or a created resource." },
        { "Authorization", "Credentials, e.g. Bearer <token>." },
        { "User-Agent", "Identifies the client software." },
        { "Accept", "Media types the client will accept." },
        { "ETag / If-None-Match", "Version tags for conditional requests (→ 304)." },
        { "Set-Cookie / Cookie", "Server sets cookies; client sends them back." },
        { "Retry-After", "Seconds (or date) to wait after 429/503." },
        { "Access-Control-Allow-Origin", "CORS: which origins may read the response." },
    }
    local function sec(name, list)
        local it = {}
        for _, c in ipairs(list) do it[#it + 1] = { c[1], c[1] .. "\n\n" .. c[2] } end
        return { name = name, items = it }
    end
    K.reference("HTTP Reference", { sec("Status codes", codes), sec("Common headers", headers) }, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_httpcodes", is_doc_only = false }
