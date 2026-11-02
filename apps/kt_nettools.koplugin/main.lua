-- Network Tools: Public IP, DNS lookup, TCP port check, HTTP headers and latency
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nettools = function(on_close)
    local K = require("ktkit")
    local socket = require("socket")
    local function timeTcp(host, port)
        local t0 = socket.gettime()
        local c = socket.tcp()
        c:settimeout(5)
        local ok, err = c:connect(host, port)
        local dt = socket.gettime() - t0
        c:close()
        return ok and string.format("open, %.0f ms", dt * 1000) or ("closed/unreachable (" .. tostring(err) .. ")")
    end
    local items = {
        { text = "My public IP & location", callback = function()
            K.work("Asking ipinfo.io…", function() return K.getJSON("https://ipinfo.io/json") end, function(d, err)
                if not d then K.info("Failed: " .. tostring(err)) return end
                K.viewer("Public IP", string.format("IP: %s\nCity: %s\nRegion: %s\nCountry: %s\nISP/Org: %s\nTimezone: %s", d.ip or "?", d.city or "?", d.region or "?", d.country or "?", d.org or "?", d.timezone or "?"), { font_size = 30 })
            end) end },
        { text = "Local addresses", callback = function()
            local out = {}
            local f = io.popen and io.popen("ip -4 addr 2>/dev/null || ifconfig 2>/dev/null")
            if f then out[#out + 1] = f:read("*a") or ""; f:close() end
            local r = io.open("/etc/resolv.conf")
            if r then out[#out + 1] = "\nresolv.conf:\n" .. (r:read("*a") or ""); r:close() end
            K.viewer("Local network", table.concat(out, "\n"), { mono = true, font_size = 20 }) end },
        { text = "DNS lookup…", callback = function() K.input("Host name", "e.g. kobo.com", function(h)
            K.work("Resolving…", function() local ip, info = socket.dns.toip(h); return ip, info end, function(ip, info)
                if not ip then K.info("Lookup failed: " .. tostring(info)) return end
                local all = {}
                for _, a in ipairs(info and info.ip or {}) do all[#all + 1] = a end
                K.viewer(h, "Addresses:\n" .. table.concat(all, "\n") .. "\n\nAliases: " .. table.concat(info and info.alias or {}, ", "), { font_size = 28 })
            end) end) end },
        { text = "TCP port check…", callback = function() K.form("Port check", { { "Host", "example.com" }, { "Port", 443, num = true } }, function(v)
            K.work("Connecting…", function() return timeTcp(v[1], tonumber(v[2]) or 80) end, function(r) K.info(v[1] .. ":" .. v[2] .. " — " .. r, 6) end) end) end },
        { text = "Latency to popular servers", callback = function()
            K.work("Measuring…", function()
                local t = {}
                for _, h in ipairs({ "1.1.1.1", "8.8.8.8", "google.com", "cloudflare.com", "wikipedia.org", "github.com" }) do t[#t + 1] = string.format("%-16s %s", h, timeTcp(h, 443)) end
                return table.concat(t, "\n")
            end, function(r) K.viewer("TCP connect latency (port 443)", r, { mono = true, font_size = 24 }) end) end },
        { text = "HTTP headers of a URL…", callback = function() K.input("URL", "https://", function(u)
            K.work("Fetching…", function()
                local http = u:find("^https") and require("ssl.https") or require("socket.http")
                local r, code, h = http.request{ url = u, method = "HEAD", headers = { ["User-Agent"] = "kobotools/2.0" } }
                local t = { "Status: " .. tostring(code) }
                for k, v in pairs(h or {}) do t[#t + 1] = k .. ": " .. tostring(v) end
                table.sort(t)
                return table.concat(t, "\n")
            end, function(r) K.viewer("Headers", r, { mono = true, font_size = 20 }) end) end, "https://") end },
    }
    K.menu{ title = "Network Tools", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nettools", is_doc_only = false }
