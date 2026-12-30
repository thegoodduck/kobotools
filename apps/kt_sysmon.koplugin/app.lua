-- System Monitor: live CPU, memory, battery, storage, network, temperatures and top processes,
-- with history graphs. Reads /proc and /sys only (ktsysmon.lua); nothing is changed on the device.
return function(on_close)
    local K = require("ktkit")
    local M = require("ktsysmon")
    local UIManager = require("ui/uimanager")
    local lfs = require("libs/libkoreader-lfs")
    local st = K.settings("sysmon")

    local INTERVALS = { 2, 5, 10 }
    local interval = st:readSetting("interval", 2)
    local page = st:readSetting("page", "overview") -- or "procs"
    local paused, alive, ticks = false, true, 0
    local G

    -- state
    local cpu_hist, mem_hist, net_hist = M.history(90), M.history(90), M.history(90)
    local prev_stat, cur_stat, cpu_pct, core_pct = nil, nil, nil, {}
    local mem = { total = 0, used = 0, avail = 0, cached = 0, buffers = 0, free = 0 }
    local bat_dir = M.batteryDir(lfs)
    local bat, bat_samples = nil, {}
    local thermal, disks, ip = {}, {}, nil
    local net_prev, net_prev_t, rx_rate, tx_rate, wifi_q, wifi_state = nil, nil, nil, nil, nil, nil
    local procs_prev, top, nprocs = nil, {}, 0
    local load, uptime = "", 0

    -- battery samples survive between runs (for the time-left estimate)
    do
        local saved = st:readSetting("bat_samples") or {}
        local now = os.time()
        for _, s in ipairs(saved) do
            if type(s) == "table" and s.t and s.p and now - s.t < 3 * 3600 then bat_samples[#bat_samples + 1] = s end
        end
    end
    local function saveBattery()
        local keep = {}
        for i = math.max(1, #bat_samples - 200), #bat_samples do keep[#keep + 1] = bat_samples[i] end
        st:saveSetting("bat_samples", keep)
        pcall(st.flush, st)
    end

    local function sample()
        ticks = ticks + 1
        local now = os.time()
        -- CPU
        cur_stat = M.parseStat(M.slurp("/proc/stat"))
        if prev_stat and cur_stat.all then
            cpu_pct = M.pct(prev_stat.all, cur_stat.all)
            for i, c in ipairs(cur_stat.cores) do core_pct[i] = M.pct(prev_stat.cores[i], c) end
            if cpu_pct then cpu_hist:push(cpu_pct) end
        end
        -- processes (CPU share needs the same two samples)
        local procs = M.readProcs(lfs)
        nprocs = #procs
        local dtotal = prev_stat and cur_stat.all and prev_stat.all and (cur_stat.all.total - prev_stat.all.total)
        top = M.topProcs(procs, procs_prev, dtotal, 14)
        procs_prev = {}
        for _, p in ipairs(procs) do procs_prev[p.pid] = p.ticks end
        prev_stat = cur_stat
        -- memory
        mem = M.parseMeminfo(M.slurp("/proc/meminfo"))
        if mem.total > 0 then mem_hist:push(mem.used * 100 / mem.total) end
        -- battery
        bat = M.readBattery(bat_dir)
        if bat and bat.pct then
            local last = bat_samples[#bat_samples]
            if last and (last.c and true or false) ~= bat.charging then bat_samples = {} last = nil end
            if not last or now - last.t >= 60 then
                bat_samples[#bat_samples + 1] = { t = now, p = bat.pct, c = bat.charging or nil }
                while #bat_samples > 0 and now - bat_samples[1].t > 3600 do table.remove(bat_samples, 1) end
                if ticks % 5 == 0 then saveBattery() end
            end
        end
        -- network
        local nd = M.parseNetdev(M.slurp("/proc/net/dev")).wlan0
        wifi_state = M.line1("/sys/class/net/wlan0/operstate")
        wifi_q = M.parseWireless(M.slurp("/proc/net/wireless"), "wlan0")
        if nd and net_prev and net_prev_t and now > net_prev_t then
            rx_rate = (nd.rx - net_prev.rx) / (now - net_prev_t)
            tx_rate = (nd.tx - net_prev.tx) / (now - net_prev_t)
            net_hist:push((rx_rate + tx_rate) / 1024)
        end
        if nd then net_prev, net_prev_t = nd, now end
        -- slower things
        if ticks % 10 == 1 then
            thermal = M.readThermal(lfs)
            local p = io.popen("ip -4 -o addr show wlan0 2>/dev/null")
            if p then local s = p:read("*a") or ""; p:close(); ip = s:match("inet (%d+%.%d+%.%d+%.%d+)") end
        end
        if ticks % 15 == 1 then
            local p = io.popen("df -k /mnt/onboard / 2>/dev/null")
            if p then disks = M.parseDf(p:read("*a")); p:close() end
        end
        local la = M.line1("/proc/loadavg") or ""
        load = la:match("^(%S+ %S+ %S+)") or ""
        uptime = tonumber((M.line1("/proc/uptime") or ""):match("^(%S+)")) or 0
    end

    -- drawing helpers
    local C = K.C
    local function card(bb, x, y, w, h, title, color)
        K.rbox(bb, x, y, w, h, K.WHITE, K.GRAY, 2, 18)
        K.fill(bb, x + 2, y + 16, 8, h - 32, color)
        K.drawTextL(bb, title, 24, x + 26, y + 12, K.DARK, true)
    end
    local function bar(bb, x, y, w, h, frac, color)
        K.rrect(bb, x, y, w, h, K.GRAY_E, math.floor(h / 2))
        local fw = math.floor(w * K.clamp(frac or 0, 0, 1))
        if fw >= h then K.rrect(bb, x, y, fw, h, color, math.floor(h / 2)) end
    end
    local function spark(bb, x, y, w, h, hist, maxv, color, label)
        K.border(bb, x, y, w, h, 1, K.LIGHT)
        for k = 1, 3 do K.fill(bb, x, y + math.floor(h * k / 4), w, 1, K.GRAY_E) end
        local n = #hist
        if n >= 2 then
            local mx = maxv
            if not mx then mx = 1; for i = 1, n do mx = math.max(mx, hist[i]) end end
            local step = w / (hist.max - 1)
            local x0 = x + w - (n - 1) * step
            for i = 1, n do
                local v = K.clamp(hist[i] / mx, 0, 1)
                local bh = math.floor((h - 4) * v)
                local xi = math.floor(x0 + (i - 1) * step)
                if bh > 0 then K.fill(bb, xi, y + h - 2 - bh, math.max(2, math.ceil(step)), bh, color) end
            end
            if label then K.drawTextL(bb, label, 18, x + 6, y + 4, K.DARK) end
        else
            K.drawText(bb, "collecting…", 20, x, y, w, h, K.GRAY)
        end
    end
    local function pctColor(p)
        if not p then return K.GRAY end
        return p < 60 and C.green or p < 85 and C.orange or C.red
    end
    local function fmtPct(p) return p and string.format("%d%%", math.floor(p + 0.5)) or "–" end

    local function paintOverview(bb, x, y, w, h)
        local gap = 14
        local hs = { 0.24, 0.18, 0.19, 0.24, 0.15 }
        local avail = h - 4 * gap
        local Y = y
        local function ch(i) return math.floor(avail * hs[i]) end
        -- CPU
        local hh = ch(1)
        card(bb, x, Y, w, hh, "CPU", C.blue)
        K.drawTextL(bb, fmtPct(cpu_pct), 72, x + 26, Y + 44, pctColor(cpu_pct), true)
        local cx, cw = x + 26, math.floor(w * 0.36)
        local cy = Y + 140
        for i, p in ipairs(core_pct) do
            if cy + 26 > Y + hh - 8 then break end
            K.drawTextL(bb, "core " .. (i - 1), 18, cx, cy - 2, K.DARK)
            bar(bb, cx + 80, cy + 2, cw - 150, 16, (p or 0) / 100, pctColor(p))
            K.drawTextL(bb, fmtPct(p), 18, cx + cw - 60, cy - 2, K.DARK)
            cy = cy + 28
        end
        local sx = x + math.floor(w * 0.42)
        spark(bb, sx, Y + 14, x + w - sx - 16, hh - 28, cpu_hist, 100, C.blue, "last " .. math.floor(cpu_hist.max * interval / 60) .. " min")
        Y = Y + hh + gap
        -- Memory
        hh = ch(2)
        card(bb, x, Y, w, hh, "MEMORY", C.purple)
        local mp = mem.total > 0 and mem.used * 100 / mem.total or nil
        K.drawTextL(bb, fmtPct(mp), 60, x + 26, Y + 40, pctColor(mp), true)
        K.drawTextL(bb, M.fmtBytes(mem.used * 1024) .. " used of " .. M.fmtBytes(mem.total * 1024), 22, x + 160, Y + 52, K.BLACK, true)
        K.drawTextL(bb, M.fmtBytes(mem.avail * 1024) .. " available · " .. M.fmtBytes(mem.cached * 1024) .. " cache", 20, x + 160, Y + 82, K.DARK)
        if mem.total > 0 then
            local bx, bw2, by, bh = x + 26, math.floor(w * 0.36) + 30, Y + hh - 40, 22
            local fu = mem.used / mem.total
            local fc = math.min(1 - fu, (mem.cached + mem.buffers) / mem.total)
            K.fill(bb, bx, by, bw2, bh, K.GRAY_E)
            K.fill(bb, bx, by, math.floor(bw2 * fu), bh, C.purple)
            K.fill(bb, bx + math.floor(bw2 * fu), by, math.floor(bw2 * fc), bh, C.lpurple)
            K.border(bb, bx, by, bw2, bh, 1, K.GRAY)
        end
        spark(bb, sx, Y + 14, x + w - sx - 16, hh - 28, mem_hist, 100, C.purple)
        Y = Y + hh + gap
        -- Battery
        hh = ch(3)
        card(bb, x, Y, w, hh, "BATTERY", C.green)
        if bat and bat.pct then
            local bc = bat.pct > 50 and C.green or bat.pct > 20 and C.orange or C.red
            K.drawTextL(bb, bat.pct .. "%", 60, x + 26, Y + 40, bc, true)
            local line = bat.status or ""
            local eta = M.batteryEta(bat_samples, bat.charging)
            if eta then line = line .. (bat.charging and " · full in " or " · about ") .. M.fmtDuration(eta * 60) .. (bat.charging and "" or " left") end
            K.drawTextL(bb, line, 22, x + 160, Y + 52, K.BLACK, true)
            local d = {}
            if bat.volts then d[#d + 1] = string.format("%.2f V", bat.volts) end
            if bat.ma then d[#d + 1] = string.format("%d mA", math.floor(bat.ma)) end
            if bat.temp then d[#d + 1] = string.format("%.0f°C", bat.temp) end
            if bat.health then d[#d + 1] = bat.health end
            if bat.cycles then d[#d + 1] = bat.cycles .. " cycles" end
            K.drawTextL(bb, table.concat(d, " · "), 20, x + 160, Y + 82, K.DARK)
            bar(bb, x + 26, Y + hh - 40, math.floor(w * 0.36) + 30, 22, bat.pct / 100, bc)
            local bh2 = M.history(60)
            for _, s in ipairs(bat_samples) do bh2:push(s.p) end
            spark(bb, sx, Y + 14, x + w - sx - 16, hh - 28, bh2, 100, C.green, "last hour")
        else
            K.drawTextL(bb, "No battery found", 30, x + 26, Y + 56, K.GRAY, true)
        end
        Y = Y + hh + gap
        -- Storage | Network
        hh = ch(4)
        local half = math.floor((w - gap) / 2)
        card(bb, x, Y, half, hh, "STORAGE", C.orange)
        local dy = Y + 50
        local shown = 0
        for _, d in ipairs(disks) do
            if shown < 2 and d.size and d.size > 0 then
                local name = d.mount == "/mnt/onboard" and "Books & apps" or d.mount == "/" and "System" or d.mount
                K.drawTextL(bb, name, 22, x + 26, dy, K.BLACK, true)
                K.drawTextL(bb, M.fmtBytes(d.avail * 1024) .. " free of " .. M.fmtBytes(d.size * 1024), 19, x + 26, dy + 30, K.DARK)
                local f = d.used / d.size
                bar(bb, x + 26, dy + 60, half - 52, 18, f, f < 0.8 and C.orange or C.red)
                dy = dy + 98
                shown = shown + 1
            end
        end
        if shown == 0 then K.drawTextL(bb, "df not available", 22, x + 26, dy, K.GRAY) end
        local nx = x + half + gap
        card(bb, nx, Y, half, hh, "WI-FI", C.teal)
        local up = wifi_state == "up"
        K.drawTextL(bb, up and "Connected" or (wifi_state and "Off" or "No Wi-Fi"), 30, nx + 26, Y + 46, up and C.teal or K.GRAY, true)
        local ny = Y + 92
        if up and wifi_q then K.drawTextL(bb, "Signal " .. wifi_q .. "%", 20, nx + 26, ny, K.BLACK); bar(bb, nx + 170, ny + 4, half - 200, 16, wifi_q / 100, C.teal) ny = ny + 32 end
        if ip then K.drawTextL(bb, "IP " .. ip, 20, nx + 26, ny, K.BLACK); ny = ny + 30 end
        if rx_rate then K.drawTextL(bb, "↓ " .. M.fmtBytes(rx_rate) .. "/s   ↑ " .. M.fmtBytes(tx_rate) .. "/s", 20, nx + 26, ny, K.DARK); ny = ny + 30 end
        if net_prev then K.drawTextL(bb, "since boot ↓ " .. M.fmtBytes(net_prev.rx) .. " ↑ " .. M.fmtBytes(net_prev.tx), 18, nx + 26, ny, K.DARK) end
        Y = Y + hh + gap
        -- System line
        hh = h - (Y - y)
        card(bb, x, Y, w, hh, "SYSTEM", K.DARK)
        local temps = {}
        for i, t in ipairs(thermal) do if i <= 3 then temps[#temps + 1] = string.format("%s %.0f°C", t.name:gsub("[-_]thermal", ""):sub(1, 12), t.c) end end
        K.drawTextL(bb, "Up " .. M.fmtDuration(uptime) .. "  ·  load " .. load .. "  ·  " .. nprocs .. " processes", 22, x + 26, Y + 46, K.BLACK, true)
        K.drawTextL(bb, #temps > 0 and table.concat(temps, "  ·  ") or "No temperature sensors", 20, x + 26, Y + 80, K.DARK)
    end

    local function paintProcs(bb, x, y, w, h)
        card(bb, x, y, w, h, "TOP PROCESSES  (by CPU since the last update, then memory)", C.blue)
        local rh = 66
        local Y = y + 52
        K.drawTextL(bb, "NAME", 20, x + 26, Y, K.DARK, true)
        K.drawTextL(bb, "CPU", 20, x + math.floor(w * 0.5), Y, K.DARK, true)
        K.drawTextL(bb, "MEMORY", 20, x + math.floor(w * 0.8), Y, K.DARK, true)
        Y = Y + 36
        local page_kb = 4
        for i, p in ipairs(top) do
            if Y + rh > y + h - 8 then break end
            if i % 2 == 0 then K.fill(bb, x + 12, Y - 6, w - 24, rh, K.GRAY_E) end
            local name = p.name
            if #name > 24 then name = name:sub(1, 23) .. "…" end
            K.drawTextL(bb, name, 26, x + 26, Y + 8, K.BLACK, true)
            K.drawTextL(bb, "pid " .. p.pid, 16, x + 26, Y + 38, K.DARK)
            local bx = x + math.floor(w * 0.5)
            bar(bb, bx, Y + 18, math.floor(w * 0.18), 18, p.cpu / 100, pctColor(p.cpu))
            K.drawTextL(bb, string.format("%.1f%%", p.cpu), 22, bx + math.floor(w * 0.19), Y + 12, K.BLACK)
            K.drawTextL(bb, M.fmtBytes(p.rss * page_kb * 1024), 24, x + math.floor(w * 0.8), Y + 12, K.BLACK, true)
            Y = Y + rh
        end
        if #top == 0 then K.drawText(bb, "collecting…", 28, x, y, w, h, K.GRAY) end
    end

    -- how long apps take to open from the launcher (kt_kit records the last 20 launches)
    local function paintLaunches(bb, x, y, w, h)
        card(bb, x, y, w, h, "APP OPENING TIMES  (from tap in the launcher to the app on screen)", C.teal)
        local log = K.settings("startup"):readSetting("log")
        if type(log) ~= "table" or #log == 0 then
            K.drawWrapped(bb, "No launches recorded yet. Open a few apps from the launcher, then come back.", 28, x + 30, y + 80, w - 60, K.GRAY, false)
            return
        end
        local n, tot, ini, sh, mx = 0, 0, 0, 0, 1
        for _, r in ipairs(log) do
            if type(r) == "table" and r.total then n = n + 1; tot = tot + r.total; ini = ini + (r.init or 0); sh = sh + (r.shell or 0); mx = math.max(mx, r.total) end
        end
        if n == 0 then return end
        K.drawTextL(bb, string.format("%.1f s", tot / n), 64, x + 30, y + 52, C.teal, true)
        K.drawTextL(bb, string.format("average of the last %d · KOReader start %.1f s · launcher to KOReader %.1f s", n, ini / n, sh / n), 22, x + 30, y + 132, K.DARK)
        local rh = math.min(52, math.floor((h - 200) / math.max(1, #log)))
        local Y = y + 180
        local lw = math.floor(w * 0.3)
        for _, r in ipairs(log) do
            if type(r) == "table" and r.total and Y + rh <= y + h - 10 then
                K.drawTextL(bb, tostring(r.app), 22, x + 30, Y + math.floor((rh - 30) / 2), K.BLACK, true)
                local bw = math.floor((w - lw - 160) * r.total / mx)
                local iw = math.floor((w - lw - 160) * math.min(r.total, r.init or 0) / mx)
                K.fill(bb, x + lw, Y + 8, bw, rh - 16, C.lteal)
                K.fill(bb, x + lw, Y + 8, iw, rh - 16, C.teal)
                K.drawTextL(bb, string.format("%.1f s", r.total), 22, x + lw + bw + 10, Y + math.floor((rh - 30) / 2), K.BLACK)
                Y = Y + rh
            end
        end
        K.drawTextL(bb, "dark part: KOReader starting and loading the apps", 18, x + 30, y + h - 34, K.DARK)
    end

    -- Storage: folder sizes, measured when the page is opened (du can take a few seconds)
    local du_top, du_apps, du_when = nil, nil, nil
    local measureSoon
    local function measure()
        local function run(root)
            local p = io.popen(M.duCommand(root))
            if not p then return {} end
            local t = p:read("*a"); p:close()
            local list = M.parseDu(t)
            for _, e in ipairs(list) do e.path = root .. "/" .. e.path end
            return list
        end
        local root = os.getenv("KT_ONBOARD") or "/mnt/onboard" -- KT_ONBOARD: another folder, for tests
        du_top = run(root)
        du_apps = run(root .. "/.kobotools")
        du_when = os.time()
    end
    local function paintStorage(bb, x, y, w, h)
        local gap = 14
        local hh = 150
        card(bb, x, y, w, hh, "STORAGE", C.orange)
        local Y = y + 46
        for _, d in ipairs(disks) do
            if (d.mount == "/mnt/onboard" or d.mount == "/") and Y + 40 <= y + hh then
                local f = d.size > 0 and d.used / d.size or 0
                K.drawTextL(bb, d.mount == "/" and "System" or "Books and apps", 22, x + 26, Y, K.BLACK, true)
                bar(bb, x + 260, Y + 4, math.floor(w * 0.42), 20, f, f < 0.8 and C.green or f < 0.95 and C.orange or C.red)
                K.drawTextL(bb, M.fmtBytes(d.avail * 1024) .. " free of " .. M.fmtBytes(d.size * 1024), 20, x + 280 + math.floor(w * 0.42), Y + 2, K.DARK)
                Y = Y + 46
            end
        end
        local function list(title, items, y0, y1, color)
            card(bb, x, y0, w, y1 - y0, title, color)
            if not items then
                K.drawText(bb, "Measuring…", 26, x, y0, w, y1 - y0, K.GRAY)
                return
            end
            if #items == 0 then
                K.drawText(bb, "Nothing here.", 24, x, y0, w, y1 - y0, K.GRAY)
                return
            end
            local mx = items[1].kb
            local rh = 44
            local n = math.min(#items, math.floor((y1 - y0 - 56) / rh))
            local lw = math.floor(w * 0.34)
            for i = 1, n do
                local e = items[i]
                local ry = y0 + 48 + (i - 1) * rh
                K.drawTextL(bb, e.name, 22, x + 26, ry + 6, K.BLACK, true)
                local bw = math.floor((w - lw - 190) * (mx > 0 and e.kb / mx or 0))
                if bw > 0 then K.fill(bb, x + lw, ry + 8, bw, rh - 18, K.lighten(color, 0.5)) end
                K.drawTextL(bb, M.fmtBytes(e.kb * 1024), 22, x + lw + bw + 10, ry + 6, K.DARK)
            end
        end
        local mid = y + hh + gap + math.floor((h - hh - 2 * gap) * 0.58)
        list("BIGGEST FOLDERS ON THE KOBO", du_top, y + hh + gap, mid, C.orange)
        list("KOBOTOOLS APP DATA (caches, saves, downloads)", du_apps, mid + gap, y + h - 40, C.teal)
        K.drawTextL(bb, du_when and ("measured " .. os.date("%H:%M", du_when) .. " · tap Storage again to measure again · Disk Usage app to dig deeper") or "", 18, x + 10, y + h - 30, K.DARK)
    end

    local function statusText()
        if paused then return "Paused" end
        return "Live · every " .. interval .. " s · " .. os.date("%H:%M:%S")
    end

    local measuring = false
    measureSoon = function()
        if measuring then return end
        measuring = true
        G.set("Measuring folders…")
        UIManager:nextTick(function()
            local ok, err = pcall(measure)
            if not ok then require("logger").err("sysmon du:", err); du_top, du_apps = {}, {} end
            measuring = false
            if alive then G.set(statusText()); G.redraw(false) end
        end)
    end


    local function rowsSpec()
        return { {
            { text = "Overview", callback = function() page = "overview"; st:saveSetting("page", page); G.redraw(true) end },
            { text = "Processes", callback = function() page = "procs"; st:saveSetting("page", page); G.redraw(true) end },
            { text = "Launches", callback = function() page = "launch"; st:saveSetting("page", page); G.redraw(true) end },
            { text = "Storage", callback = function()
                page = "storage"; st:saveSetting("page", page)
                du_top, du_apps = nil, nil
                G.redraw(true)
                measureSoon()
            end },
        }, {
            { text = "Pause", callback = function()
                paused = not paused
                K.setBtn(G.buttons[2][1], paused and "Resume" or "Pause")
                G.set(statusText()); G.redraw(false)
            end },
            { text = "Every " .. interval .. " s", callback = function()
                local k = 1
                for i, v in ipairs(INTERVALS) do if v == interval then k = i end end
                interval = INTERVALS[k % #INTERVALS + 1]
                st:saveSetting("interval", interval)
                K.setBtn(G.buttons[2][2], "Every " .. interval .. " s")
                G.set(statusText()); G.redraw(false)
            end },
        } }
    end

    G = K.game{ title = "System Monitor", color = C.navy,
        paint = function(bb, x, y, w, h)
            K.fill(bb, x, y, w, h, K.WHITE)
            if page == "procs" then paintProcs(bb, x, y, w, h)
            elseif page == "launch" then paintLaunches(bb, x, y, w, h)
            elseif page == "storage" then paintStorage(bb, x, y, w, h)
            else paintOverview(bb, x, y, w, h) end
        end,
        on_close = on_close,
        on_exit = function() alive = false; saveBattery(); pcall(st.flush, st) end,
        rows = rowsSpec(),
        on_swipe = function(dir)
            local order = { "overview", "procs", "launch", "storage" }
            local k = 1
            for i, p in ipairs(order) do if p == page then k = i end end
            if dir == "west" then k = k % #order + 1 elseif dir == "east" then k = (k - 2) % #order + 1 else return end
            page = order[k]; st:saveSetting("page", page); G.redraw(true)
            if page == "storage" and not du_top then measureSoon() end
        end }
    sample()
    G.set(statusText())
    G.show()
    if page == "storage" then measureSoon() end
    local function tick()
        if not alive then return end
        if not paused then
            local ok, err = pcall(sample)
            if not ok then require("logger").err("sysmon:", err) end
            G.set(statusText())
            G.redraw(ticks % 30 == 0) -- a full refresh now and then clears e-ink ghosting
        end
        UIManager:scheduleIn(interval, tick)
    end
    UIManager:scheduleIn(math.min(interval, 2), tick)
end
