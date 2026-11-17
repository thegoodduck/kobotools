-- Bluetooth: list / scan / connect / disconnect / forget devices, and play a test tone.
--
-- Kobo MTK models (Clara Colour, Libra Colour, Clara BW) run MediaTek's Bluedroid stack behind a BlueZ-style
-- D-Bus API at com.kobo.mtk.bluedroid (Adapter1/Device1 on /org/bluez/hci0, plus Kobo's BluedroidManager1
-- On/Off on /). Audio goes through GStreamer's "mtkbtmwrpcaudiosink" (Bluedroid Audio Sink), which is what
-- Nickel's audiobook player uses. Mechanism found on the device with BT Check; the D-Bus names match the
-- ones documented by the kobo.koplugin project (github.com/ogkevin/kobo.koplugin).
--
-- SAFETY: any D-Bus call to com.kobo.mtk.bluedroid starts the daemon, and starting it before the WMT radio
-- modules + firmware daemon are loaded can kernel-panic the device. Nickel loads that stack when Bluetooth
-- is on in its Settings, and it keeps running inside Claude Apps. So this app ONLY talks to the daemon when
-- the stack is already up (mtkbtd running, wmt_cdev_bt loaded, /dev/stpbt present); otherwise it asks the
-- user to switch Bluetooth on in the Kobo's Settings. It never loads modules or touches the radio itself.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bluetooth = function(on_close)
    local KT = package.loaded["kt_common"]
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local lfs = require("libs/libkoreader-lfs")
    local logger = require("logger")

    local DEST = "com.kobo.mtk.bluedroid"
    local ADAPTER = "/org/bluez/hci0"
    -- testing hooks (PC harness): KT_BT_DBUS = a stub replacing dbus-send; KT_BT_FAKE=1 skips the stack check
    local DBUS = os.getenv("KT_BT_DBUS") or "dbus-send"
    local GST = os.getenv("KT_BT_GST") or "gst-launch-1.0"
    local FAKE = os.getenv("KT_BT_FAKE") == "1"
    local dir = KT.dataDir("bluetooth")
    local LOG = dir .. "/log.txt"
    local OPLOG = "/tmp/kt-bt-op.txt"
    local SNDLOG = "/tmp/kt-bt-sound.txt"

    local function log(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        local line = os.date("%H:%M:%S ") .. table.concat(parts, " ")
        logger.info("kt_bluetooth:", line)
        local f = io.open(LOG, "a")
        if f then f:write(line, "\n"); f:close() end
    end
    pcall(function() -- keep the log small
        local a = lfs.attributes(LOG)
        if a and a.size > 200000 then os.remove(LOG) end
    end)

    local function readf(p, n)
        local f = io.open(p, "rb"); if not f then return nil end
        local d = f:read(n or "*a"); f:close(); return d
    end

    -- is the radio stack already up? (see SAFETY above)
    local function stackReady()
        if FAKE then return true end
        if not (readf("/proc/modules") or ""):find("wmt_cdev_bt", 1, true) then return false, "radio driver not loaded" end
        if not lfs.attributes("/dev/stpbt", "mode") then return false, "no /dev/stpbt" end
        local running = false
        pcall(function()
            for n in lfs.dir("/proc") do
                if n:match("^%d+$") and (readf("/proc/" .. n .. "/cmdline", 200) or ""):find("/usr/local/Kobo/mtkbtd", 1, true) then
                    running = true; break
                end
            end
        end)
        if not running then return false, "Bluetooth service not running" end
        return true
    end

    local function validPath(p) return type(p) == "string" and p:match("^/org/bluez/hci0/dev_[0-9A-Fa-f_]+$") ~= nil end

    -- one synchronous, short D-Bus call (only for quick property reads / the device list)
    local function call(args)
        local cmd = string.format("%s --system --print-reply --reply-timeout=5000 --dest=%s %s 2>&1", DBUS, DEST, args)
        local p = io.popen(cmd)
        if not p then return nil end
        local out = p:read("*a") or ""
        local ok = p:close()
        return out, ok
    end
    -- a slow call (Connect / Pair can take 10+ s): run it detached, poll OPLOG for the result
    local busy, busy_t, busy_what
    local function callAsync(what, args)
        os.remove(OPLOG)
        local cmd = string.format("( %s --system --print-reply --reply-timeout=25000 --dest=%s %s > %s.tmp 2>&1; echo \"rc=$?\" >> %s.tmp; mv %s.tmp %s ) >/dev/null 2>&1 &",
            DBUS, DEST, args, OPLOG, OPLOG, OPLOG, OPLOG)
        log("run", what, args)
        busy, busy_t, busy_what = true, os.time(), what
        os.execute(cmd)
    end

    -- parse GetManagedObjects (dbus-send --print-reply text)
    local function parseObjects(out)
        local devs, adapter = {}, {}
        local cur, key, in_uuids
        local function store(k, v)
            local t = cur or adapter
            t[k] = v
        end
        for line in out:gmatch("[^\n]+") do
            local path = line:match('^%s*object path "([^"]+)"%s*$')
            if path then
                if validPath(path) then cur = { path = path, uuids = {} }; devs[#devs + 1] = cur
                elseif path == ADAPTER then cur = nil end
                key, in_uuids = nil, false
            else
                local k = line:match('^%s*string "([%w]+)"%s*$')
                if k and not in_uuids then key = k
                elseif in_uuids then
                    local u = line:match('string "(%x+%-[%x%-]+)"')
                    if u and cur then cur.uuids[#cur.uuids + 1] = u:lower() end
                    if line:match("^%s*%]") then in_uuids = false end
                elseif key then
                    local s = line:match('^%s*variant%s+string "(.*)"%s*$')
                    local b = line:match('^%s*variant%s+boolean (%a+)')
                    local n = line:match('^%s*variant%s+u?int%d+ (%-?%d+)')
                    if s then store(key, s); key = nil
                    elseif b then store(key, b == "true"); key = nil
                    elseif n then store(key, tonumber(n)); key = nil
                    elseif line:match("^%s*variant%s+array %[") then
                        if key == "UUIDs" then in_uuids = true end
                        key = nil
                    end
                end
            end
        end
        for _, d in ipairs(devs) do
            local audio = false
            for _, u in ipairs(d.uuids) do
                local short = u:sub(5, 8)
                if short == "110b" or short == "110d" or short == "111e" or short == "1108" then audio = true end
            end
            if type(d.Icon) == "string" and (d.Icon:find("audio") or d.Icon:find("headset") or d.Icon:find("headphone")) then audio = true end
            d.audio = audio
            local nm = (type(d.Alias) == "string" and d.Alias ~= "") and d.Alias or d.Name
            d.label = (type(nm) == "string" and nm ~= "") and nm or (d.Address or d.path:match("dev_(.*)"):gsub("_", ":"))
        end
        -- connected first, then paired, then audio, then by name
        table.sort(devs, function(a, b)
            local ka = (a.Connected and 0 or 4) + (a.Paired and 0 or 2) + (a.audio and 0 or 1)
            local kb = (b.Connected and 0 or 4) + (b.Paired and 0 or 2) + (b.audio and 0 or 1)
            if ka ~= kb then return ka < kb end
            return a.label:lower() < b.label:lower()
        end)
        return devs, adapter
    end

    local state = { ready = false, why = "", powered = nil, devs = {}, msg = "", scanning = false, page = 1 }
    local G

    local function refresh()
        local ok, why = stackReady()
        state.ready, state.why = ok, why or ""
        if not ok then state.devs = {}; return end
        local out = call("/ org.freedesktop.DBus.ObjectManager.GetManagedObjects")
        if out then
            local devs, ad = parseObjects(out)
            state.devs = devs
            state.powered = ad.Powered
            state.discovering = ad.Discovering
        end
    end

    -- ------------------------------------------------------------------ drawing
    local ROW_H = 118
    local geo = {}
    local function perPage(h) return math.max(1, math.floor((h - 40) / ROW_H)) end

    local function paint(bb, x, y, w, h)
        geo.ox, geo.oy, geo.h = x, y, h
        K.fill(bb, x, y, w, h, K.WHITE)
        if not state.ready then
            local lines = { "Bluetooth is off.", "",
                "Turn it on on the Kobo itself:", "Kobo home → Settings → Bluetooth → On,",
                "then come back to Claude Apps.", "",
                "(This app never starts the Bluetooth radio", "by itself: on this Kobo that can crash it.)" }
            for i, l in ipairs(lines) do K.drawText(bb, l, i == 1 and 40 or 30, x + 20, y + 80 + (i - 1) * 54, w - 40, 50, i == 1 and K.BLACK or K.DARK, i == 1) end
            K.drawText(bb, "(" .. state.why .. ")", 24, x, y + h - 60, w, 40, K.GRAY)
            return
        end
        local n = perPage(h)
        local pages = math.max(1, math.ceil(#state.devs / n))
        if state.page > pages then state.page = pages end
        geo.rows = {}
        if #state.devs == 0 then
            K.drawText(bb, "No devices yet. Tap Scan, and put your headphones in pairing mode.", 28, x + 20, y + 100, w - 40, 60, K.DARK)
        end
        for i = 1, n do
            local d = state.devs[(state.page - 1) * n + i]
            if not d then break end
            local ry = y + 20 + (i - 1) * ROW_H
            local bg = d.Connected and K.rgb(0xDD, 0xF3, 0xE4) or (d.Paired and K.rgb(0xEE, 0xF2, 0xFA) or K.rgb(0xF4, 0xF4, 0xF4))
            K.rrect(bb, x + 20, ry, w - 40, ROW_H - 14, bg, 16)
            local icon = d.audio and "♫" or ((type(d.Icon) == "string" and d.Icon:find("keyboard")) and "⌨" or "✱")
            K.drawText(bb, icon, 44, x + 30, ry, 80, ROW_H - 14, d.audio and K.C.purple or K.DARK, true)
            K.drawTextL(bb, d.label:sub(1, 34), 32, x + 120, ry + 14, K.BLACK, true)
            local sub = (d.Connected and "● Connected" or (d.Paired and "Paired" or "Not paired"))
                .. (d.audio and " · audio" or "") .. "  " .. (d.Address or "")
            K.drawTextL(bb, sub, 24, x + 120, ry + 62, d.Connected and K.C.green or K.DARK, d.Connected)
            geo.rows[#geo.rows + 1] = { y = ry - y, h = ROW_H - 14, d = d }
        end
        if pages > 1 then
            K.drawText(bb, string.format("page %d / %d  (swipe)", state.page, pages), 24, x, y + h - 40, w, 36, K.GRAY)
        end
    end

    local function setStatus()
        if not state.ready then G.set("Bluetooth is off on the Kobo"); return end
        local nconn = 0
        for _, d in ipairs(state.devs) do if d.Connected then nconn = nconn + 1 end end
        local s = (state.powered == false and "Bluetooth: off" or "Bluetooth: on")
            .. (nconn > 0 and (" · " .. nconn .. " connected") or "")
            .. (state.scanning and " · scanning…" or "")
            .. (busy and (" · " .. busy_what .. "…") or "")
        if state.msg ~= "" then s = state.msg end
        G.set(s)
    end
    local function redraw() setStatus(); G.redraw() end

    -- ------------------------------------------------------------------ polling (1.5 s while something runs)
    local poll_on = false
    local scan_end = 0
    local function poll()
        poll_on = false
        if busy then
            local res = readf(OPLOG)
            if res then
                local rc = tonumber(res:match("rc=(%d+)")) or 1
                local err = res:match("Error [%w%.]+: ([^\n]+)") or res:match("Error ([^\n]+)")
                log(busy_what, "rc=" .. rc, err or "")
                state.msg = rc == 0 and ("✓ " .. busy_what .. " done") or ("✗ " .. busy_what .. " failed" .. (err and (": " .. err:sub(1, 60)) or ""))
                busy = false
                refresh()
            elseif os.time() - busy_t > 40 then
                state.msg = "✗ " .. busy_what .. ": no answer"; busy = false
            end
        end
        if state.scanning then
            if os.time() >= scan_end then
                state.scanning = false
                call(ADAPTER .. " org.bluez.Adapter1.StopDiscovery")
                state.msg = "Scan finished"
            end
            refresh()
        end
        redraw()
        if busy or state.scanning then poll_on = true; UIManager:scheduleIn(1.5, poll) end
    end
    local function startPoll() if not poll_on then poll_on = true; UIManager:scheduleIn(1.5, poll) end end

    -- ------------------------------------------------------------------ actions
    local function devAction(d, what)
        if not validPath(d.path) then return end
        if busy then K.info("Wait for the current action to finish.", 2); return end
        state.msg = ""
        if what == "connect" then
            -- trust it first so it can reconnect by itself later (quick)
            call(d.path .. " org.freedesktop.DBus.Properties.Set string:org.bluez.Device1 string:Trusted variant:boolean:true")
            callAsync("Connect " .. d.label, d.path .. " org.bluez.Device1.Connect")
        elseif what == "pair" then
            callAsync("Pair " .. d.label, d.path .. " org.bluez.Device1.Pair")
        elseif what == "disconnect" then
            callAsync("Disconnect " .. d.label, d.path .. " org.bluez.Device1.Disconnect")
        elseif what == "forget" then
            callAsync("Forget " .. d.label, ADAPTER .. " org.bluez.Adapter1.RemoveDevice objpath:" .. d.path)
        end
        redraw(); startPoll()
    end

    local function testSound()
        local any = false
        for _, d in ipairs(state.devs) do if d.Connected and d.audio then any = true end end
        if not any then
            K.info("Connect headphones or a speaker first (a ♫ device).", 3)
            return
        end
        -- 3 s of a 440 Hz tone through the Bluedroid audio sink (what Nickel's audiobook player uses)
        local cmd = string.format("( %s -q audiotestsrc num-buffers=130 freq=440 volume=0.4 ! audioconvert ! audioresample ! mtkbtmwrpcaudiosink > %s 2>&1; echo \"rc=$?\" >> %s ) >/dev/null 2>&1 &",
            GST, SNDLOG, SNDLOG)
        os.remove(SNDLOG)
        log("test sound")
        os.execute(cmd)
        state.msg = "♫ Playing a 3 s test tone…"
        redraw()
        -- opening the A2DP stream takes a few seconds: wait for gst-launch to finish (up to 20 s)
        local tries = 0
        local function check()
            tries = tries + 1
            local r = readf(SNDLOG) or ""
            local rc = tonumber(r:match("rc=(%d+)"))
            if not rc and tries < 10 then UIManager:scheduleIn(2, check); return end
            log("test sound result", (r:gsub("\n", " | ")))
            if rc == 0 then state.msg = "✓ Test tone played. Did you hear it?"
            elseif not rc then state.msg = "✗ Test tone: no answer after 20 s"
            else
                local err = r:match("ERROR[^\n]*") or r:gsub("rc=%d+", ""):gsub("%s+", " ")
                state.msg = "✗ Test tone failed: " .. err:sub(1, 70)
            end
            redraw()
        end
        UIManager:scheduleIn(3, check)
    end

    local function tap(tx, ty)
        if not state.ready or not geo.rows then return end
        for _, r in ipairs(geo.rows) do
            if ty >= r.y and ty <= r.y + r.h then
                local d = r.d
                local opts, acts = {}, {}
                if d.Connected then opts[#opts + 1] = "Disconnect"; acts[#acts + 1] = "disconnect"
                else opts[#opts + 1] = "Connect"; acts[#acts + 1] = "connect" end
                if not d.Paired then opts[#opts + 1] = "Pair"; acts[#acts + 1] = "pair" end
                if d.Paired then opts[#opts + 1] = "Forget this device"; acts[#acts + 1] = "forget" end
                K.choose(d.label, opts, function(i)
                    if acts[i] == "forget" then
                        K.confirm("Forget " .. d.label .. "? You'll have to pair it again.", function() devAction(d, "forget") end, "Forget")
                    else devAction(d, acts[i]) end
                end)
                return
            end
        end
    end

    local function scan()
        if not state.ready then refresh(); redraw(); return end
        if state.powered == false then K.info("Turn Bluetooth on first.", 2); return end
        state.msg = ""
        call(ADAPTER .. " org.bluez.Adapter1.StartDiscovery")
        state.scanning, scan_end = true, os.time() + 20
        log("scan")
        redraw(); startPoll()
    end

    local function power()
        if not state.ready then refresh(); redraw(); return end
        if state.powered == false then
            -- the radio stack is loaded (stackReady), so On() is the safe path Nickel uses
            call("/ com.kobo.bluetooth.BluedroidManager1.On")
            call(ADAPTER .. " org.freedesktop.DBus.Properties.Set string:org.bluez.Adapter1 string:Powered variant:boolean:true")
            log("power on")
        else
            K.confirm("Turn Bluetooth off? To turn it on again later you may need the Kobo's own Settings.", function()
                call(ADAPTER .. " org.freedesktop.DBus.Properties.Set string:org.bluez.Adapter1 string:Powered variant:boolean:false")
                log("power off")
                refresh(); redraw()
            end, "Turn off")
            return
        end
        refresh(); redraw()
    end

    G = K.game{ title = "Bluetooth", color = K.C.blue, paint = paint, tap = tap, on_close = function()
            if state.scanning then pcall(call, ADAPTER .. " org.bluez.Adapter1.StopDiscovery") end
            on_close()
        end,
        on_swipe = function(dir)
            if dir == "west" or dir == "north" then state.page = state.page + 1
            elseif (dir == "east" or dir == "south") and state.page > 1 then state.page = state.page - 1 end
            redraw()
        end,
        rows = {
            { { text = "Scan", callback = scan },
              { text = "Refresh", callback = function() state.msg = ""; refresh(); redraw() end },
              { text = "On / Off", callback = power } },
            { { text = "♫ Test sound", callback = testSound },
              { text = "Exit", callback = function() G.exit() end } },
        } }
    refresh()
    log("open; ready=" .. tostring(state.ready), state.why, "devices=" .. #state.devs)
    setStatus()
    G.show()
end

local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bluetooth", is_doc_only = false }
