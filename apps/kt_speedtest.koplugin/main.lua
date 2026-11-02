-- Speed Test: Measure download speed and latency using Cloudflare's speed servers
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.speedtest = function(on_close)
    local K = require("ktkit")
    local socket = require("socket")
    local results = {}
    local G
    local function run()
        K.work("Testing… (about 10 s)", function()
            local r = {}
            local t0 = socket.gettime()
            local ok = K.fetch("https://speed.cloudflare.com/__down?bytes=1000")
            r.latency = ok and (socket.gettime() - t0) * 1000 or nil
            for _, size in ipairs({ 1000000, 5000000 }) do
                local t1 = socket.gettime()
                local body = K.fetch("https://speed.cloudflare.com/__down?bytes=" .. size)
                local dt = socket.gettime() - t1
                if body then r[#r + 1] = { size = #body, mbps = #body * 8 / dt / 1e6, secs = dt } end
            end
            return r
        end, function(r)
            r.when = os.date("%H:%M")
            table.insert(results, 1, r)
            G.set(r[#r] and string.format("Download %.1f Mbit/s   latency %d ms", r[#r].mbps, r.latency or 0) or "Test failed (offline?)")
            G.redraw(true)
        end)
    end
    G = K.game{ title = "Speed Test", color = K.C.blue, on_close = on_close, paint = function(bb, x, y, w, h)
        local last = results[1]
        local mbps = last and last[#last] and last[#last].mbps or 0
        local cx, cy, R = x + math.floor(w / 2), y + math.floor(h * 0.42), math.floor(math.min(w, h) * 0.36)
        -- gauge 0..50 Mbit/s
        for i = 0, 50 do
            local a = math.pi * (1 - i / 50)
            local col = i <= mbps and (i < 10 and K.C.red or (i < 25 and K.C.orange or K.C.green)) or K.GRAY_E
            K.line(bb, cx + math.cos(a) * (R - 50), cy - math.sin(a) * (R - 50), cx + math.cos(a) * R, cy - math.sin(a) * R, 12, col)
        end
        K.drawText(bb, last and string.format("%.1f", mbps) or "—", 140, x, cy - 200, w, 180, K.BLACK, true)
        K.drawText(bb, "Mbit/s", 40, x, cy - 10, w, 60, K.DARK)
        if last then K.drawText(bb, string.format("Latency %d ms", last.latency or 0), 36, x, cy + 60, w, 60, K.C.blue, true) end
        for i, r in ipairs(results) do
            if i > 5 then break end
            K.drawText(bb, string.format("%s  %.1f Mbit/s  %d ms", r.when, r[#r] and r[#r].mbps or 0, r.latency or 0), 28, x, y + h - 230 + (i - 1) * 44, w, 44, K.DARK)
        end
    end, rows = { { { text = "Run test", bg = K.C.lblue, callback = run } } } }
    G.set("Tap Run test (uses about 6 MB)"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_speedtest", is_doc_only = false }
