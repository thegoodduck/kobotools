-- Subnet Calculator: IPv4 CIDR calculator: network, broadcast, host range, mask and host count
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.subnet = function(on_close)
    local K = require("ktkit")
    local function ip2n(s) local a, b, c, d = s:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$"); if not a then return nil end return ((tonumber(a) * 256 + tonumber(b)) * 256 + tonumber(c)) * 256 + tonumber(d) end
    local function n2ip(n) n = n % 4294967296; return string.format("%d.%d.%d.%d", math.floor(n / 16777216), math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256) end
    K.calcApp{ app = "subnet", title = "Subnet Calculator", on_close = on_close, mono = true,
        inputs = { { key = "c", label = "Address/prefix", default = "192.168.1.130/26" } },
        compute = function(v)
            local ip, p = tostring(v.c):match("^%s*([%d%.]+)/(%d+)")
            local n = ip and ip2n(ip)
            p = tonumber(p)
            if not n or not p or p > 32 then return "Use a.b.c.d/nn" end
            local size = 2 ^ (32 - p)
            local net = math.floor(n / size) * size
            local bc = net + size - 1
            local mask = 4294967296 - size
            local cls = n < 2147483648 and "A" or (n < 3221225472 and "B" or (n < 3758096384 and "C" or "D/E"))
            local private = (n >= ip2n("10.0.0.0") and n <= ip2n("10.255.255.255")) or (n >= ip2n("172.16.0.0") and n <= ip2n("172.31.255.255")) or (n >= ip2n("192.168.0.0") and n <= ip2n("192.168.255.255"))
            return { { "Network", n2ip(net) .. "/" .. p }, { "Netmask", n2ip(mask) }, { "Wildcard", n2ip(size - 1) }, { "Broadcast", n2ip(bc) },
                { "First host", p >= 31 and n2ip(net) or n2ip(net + 1) }, { "Last host", p >= 31 and n2ip(bc) or n2ip(bc - 1) },
                { "Usable hosts", string.format("%d", p >= 31 and size or size - 2) }, { "Class / private", cls .. " / " .. (private and "private" or "public") } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_subnet", is_doc_only = false }
