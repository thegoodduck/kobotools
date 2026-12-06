-- kt_spotify setup server: a tiny web page served by the Kobo on the local Wi-Fi, so the login is
-- done on the phone (copy/paste there) instead of typing a 32-character Client ID and a 200-character
-- code on the e-ink keyboard. Polled from the UI loop (accept is non-blocking); only runs while the
-- setup screen is open, and only accepts requests from the local network.
local logger = require("logger")

local M = {}
M.PORT = 8899

local function esc(s)
    return (tostring(s or ""):gsub("[&<>\"]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }))
end
M.esc = esc

-- The Kobo's address on the Wi-Fi (no packet is sent: connecting a UDP socket only picks a route).
function M.localIP()
    local ok, ip = pcall(function()
        local socket = require("socket")
        local u = socket.udp()
        u:setpeername("10.255.255.255", 80)
        local a = u:getsockname()
        u:close()
        return a
    end)
    if ok and ip and ip ~= "0.0.0.0" then return ip end
    return nil
end

local function isLocal(ip)
    return ip == "127.0.0.1" or ip:match("^10%.") or ip:match("^192%.168%.")
        or (ip:match("^172%.(%d+)%.") and tonumber(ip:match("^172%.(%d+)%.")) >= 16 and tonumber(ip:match("^172%.(%d+)%.")) <= 31)
end
M.isLocal = isLocal

-- Parse "a=1&b=2" (application/x-www-form-urlencoded)
function M.parseForm(body, urldecode)
    local t = {}
    for k, v in tostring(body or ""):gmatch("([^&=]+)=([^&]*)") do t[urldecode(k)] = urldecode(v) end
    return t
end

local PAGE = [[<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Spotify for Kobo</title><style>
body{font:17px/1.45 system-ui,sans-serif;margin:0;padding:18px;background:#121212;color:#eee;max-width:640px}
h1{font-size:22px;color:#1ed760}h2{font-size:17px;margin-top:26px}input,textarea{width:100%;box-sizing:border-box;font:16px monospace;padding:10px;border-radius:8px;border:1px solid #555;background:#222;color:#fff}
button{margin-top:10px;font-size:17px;padding:12px 18px;border:0;border-radius:24px;background:#1ed760;color:#000;font-weight:700}
code{background:#333;padding:2px 5px;border-radius:4px;word-break:break-all}.msg{padding:12px;border-radius:8px;background:#333}.ok{background:#14532d}.err{background:#7f1d1d}
ol li{margin-bottom:8px}</style></head><body><h1>Spotify for Kobo</h1>%s</body></html>]]

function M.page(state)
    local p = {}
    if state.msg then p[#p + 1] = '<p class="msg ' .. (state.ok and "ok" or "err") .. '">' .. esc(state.msg) .. "</p>" end
    if state.done then
        p[#p + 1] = "<p>All set — you can close this page. The Kobo now shows your player.</p>"
        return (PAGE:gsub("%%s", function() return table.concat(p) end))
    end
    p[#p + 1] = [[<h2>1. Your Spotify app (one time)</h2><ol>
<li>Open <a style="color:#1ed760" href="https://developer.spotify.com/dashboard" target="_blank">developer.spotify.com/dashboard</a>, log in, <b>Create app</b>.</li>
<li>Any name/description. <b>Redirect URI</b>: <code>]] .. esc(state.redirect) .. [[</code> (exactly). Tick <b>Web API</b>. Save.</li>
<li>Copy its <b>Client ID</b> into the box below.</li></ol>
<p>Since 2026 Spotify only lets such apps work for an account with <b>Premium</b>. To use a different
Spotify account than the one that made the app, add its email under <b>User Management</b> in the app's settings (up to 5).</p>
<form method="post" action="/login"><input name="client_id" placeholder="Client ID (32 characters)" value="]] .. esc(state.client_id or "") .. [[" autocomplete="off">
<button>2. Log in to Spotify</button></form>
<h2>3. After you tap "Agree"</h2><p>Your browser goes to a <code>127.0.0.1</code> address that doesn't load — that's expected.
Copy that whole address from the address bar and paste it here:</p>
<form method="post" action="/code"><textarea name="url" rows="4" placeholder="http://127.0.0.1:8888/callback?code=..."></textarea>
<button>Finish</button></form>]]
    -- gsub, not format: the CSS is full of literal '%'
    return (PAGE:gsub("%%s", function() return table.concat(p) end))
end

-- handlers: { login = function(client_id) -> url or nil, err ;  code = function(text) -> ok, err }
function M.start(handlers, urldecode)
    local socket = require("socket")
    local srv, err = socket.bind("*", M.PORT)
    if not srv then return nil, "cannot open port " .. M.PORT .. ": " .. tostring(err) end
    srv:settimeout(0)
    local self = { srv = srv, state = { redirect = handlers.redirect, client_id = handlers.client_id } }

    local function respond(c, status, body, extra)
        local hdr = "HTTP/1.0 " .. status .. "\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n"
            .. "Content-Length: " .. #body .. "\r\nConnection: close\r\n" .. (extra or "") .. "\r\n"
        c:send(hdr .. body)
    end

    local function handle(c)
        c:settimeout(3)
        local ip = c:getpeername()
        if not ip or not isLocal(ip) then return respond(c, "403 Forbidden", "local network only") end
        local line = c:receive("*l")
        if not line then return end
        local method, path = line:match("^(%u+)%s+(%S+)")
        local len = 0
        while true do
            local h = c:receive("*l")
            if not h or h == "" then break end
            local n = h:match("^[Cc]ontent%-[Ll]ength:%s*(%d+)")
            if n then len = math.min(tonumber(n), 8192) end
        end
        local body = len > 0 and c:receive(len) or ""
        local f = M.parseForm(body, urldecode)
        local st = self.state
        st.msg, st.ok = nil, nil
        if method == "POST" and path == "/login" then
            st.client_id = f.client_id
            local url, e = handlers.login(f.client_id)
            if url then return respond(c, "303 See Other", "", "Location: " .. url .. "\r\n") end
            st.msg = e
        elseif method == "POST" and path == "/code" then
            local ok, e = handlers.code(f.url)
            if ok then st.done, st.ok, st.msg = true, true, "Logged in." else st.msg = e end
        elseif path ~= "/" then
            return respond(c, "404 Not Found", "not found")
        end
        respond(c, "200 OK", M.page(st))
    end

    -- Serve whatever is waiting (call about once a second). Returns true once login finished.
    function self.poll()
        for _ = 1, 4 do
            local c = srv:accept()
            if not c then break end
            local ok, e = pcall(handle, c)
            if not ok then logger.warn("kt_spotify setup:", e) end
            pcall(function() c:close() end)
        end
        return self.state.done == true
    end
    function self.stop() pcall(function() srv:close() end) end
    return self
end

return M
