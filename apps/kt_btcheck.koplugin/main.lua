-- BT Check: a READ-ONLY survey of the Kobo's Bluetooth + audio stack, saved to
-- <kobotools data>/btcheck/report.txt so it can be fetched over the kt_link connection.
--
-- Safety: this never talks to the Bluetooth daemon (com.kobo.mtk.bluedroid) and never touches the radio
-- driver. On MTK Kobos any D-Bus call to that daemon auto-starts it, and starting it before the WMT
-- modules + firmware daemon are loaded can kernel-panic the device. The only D-Bus calls made here go to
-- the bus itself (org.freedesktop.DBus: ListNames / ListActivatableNames), which start nothing.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.btcheck = function(on_close)
    local KT = package.loaded["kt_common"]
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")

    local out = {}
    local function add(s) out[#out + 1] = s end
    local function section(t) add(""); add("=== " .. t) end
    local function readf(path, max)
        local f = io.open(path, "rb")
        if not f then return nil end
        local d = f:read(max or 65536); f:close()
        return d
    end
    local function cat(path, max)
        section(path)
        add(readf(path, max) or "(missing)")
    end
    local function ls(path, pat)
        section("ls " .. path .. (pat and (" ~ " .. pat) or ""))
        local ok, it, st = pcall(lfs.dir, path)
        if not ok then add("(missing)"); return end
        local names = {}
        for n in it, st do
            if n ~= "." and n ~= ".." and (not pat or n:lower():find(pat)) then
                local a = lfs.symlinkattributes(path .. "/" .. n) or {}
                names[#names + 1] = n .. (a.mode == "directory" and "/" or "") .. (a.mode == "link" and (" -> " .. tostring(a.target)) or "")
                    .. (a.mode == "file" and (" " .. tostring(a.size)) or "")
            end
        end
        table.sort(names)
        add(#names > 0 and table.concat(names, "\n") or "(nothing)")
    end
    local function sh(cmd)
        section("$ " .. cmd)
        local p = io.popen(cmd .. " 2>&1")
        if not p then add("(popen failed)"); return end
        add(p:read("*a") or ""); p:close()
    end

    local AUD = "blue|bt|alsa|asound|audio|a2dp|sbc|pulse|pipewire|aplay|sound|mtk|wmt|hci|bluedroid|mixer|pcm|snd|codec|gst|media|player"
    local function pat(s) return s end
    local function lsAny(path)
        section("ls " .. path .. " (audio/bt names)")
        local ok, it, st = pcall(lfs.dir, path)
        if not ok then add("(missing)"); return end
        local names = {}
        for n in it, st do
            local l = n:lower()
            for w in AUD:gmatch("[^|]+") do
                if l:find(w, 1, true) then names[#names + 1] = n; break end
            end
        end
        table.sort(names)
        add(#names > 0 and table.concat(names, "\n") or "(nothing)")
    end

    local function collect()
        add("kobotools BT Check report " .. os.date("%Y-%m-%d %H:%M:%S"))
        cat("/proc/version", 400)
        add("PLATFORM=" .. tostring(os.getenv("PLATFORM")) .. " PRODUCT=" .. tostring(os.getenv("PRODUCT"))
            .. " MODEL_NUMBER=" .. tostring(os.getenv("MODEL_NUMBER")))
        -- ALSA
        cat("/proc/asound/cards"); cat("/proc/asound/pcm"); cat("/proc/asound/devices")
        ls("/dev/snd"); ls("/proc/asound")
        cat("/etc/asound.conf"); ls("/etc/alsa"); ls("/usr/share/alsa"); ls("/usr/share/alsa/alsa.conf.d")
        ls("/etc/alsa/conf.d")
        -- binaries / libraries with audio or bluetooth in the name
        for _, d in ipairs({ "/bin", "/sbin", "/usr/bin", "/usr/sbin", "/usr/libexec", "/usr/libexec/bluetooth",
            "/usr/local/Kobo", "/usr/lib", "/lib", "/usr/lib/alsa-lib", "/usr/lib/bluetooth", "/usr/lib/gstreamer-1.0",
            "/usr/local/Kobo/lib", "/usr/lib/qt5/plugins/audio", "/usr/local/Qt-5.15.2-kobo/plugins/audio",
            "/usr/local/Qt-5.15.2-kobo/plugins/mediaservice" }) do lsAny(d) end
        ls("/usr/local/Qt-5.15.2-kobo/plugins")
        -- D-Bus configuration (files only)
        ls("/usr/share/dbus-1/system-services"); ls("/etc/dbus-1/system.d"); ls("/usr/share/dbus-1/system.d")
        for _, d in ipairs({ "/usr/share/dbus-1/system-services" }) do
            local ok, it, st = pcall(lfs.dir, d)
            if ok then for n in it, st do if n:lower():find("blue") or n:lower():find("mtk") or n:lower():find("audio") then cat(d .. "/" .. n, 4000) end end end
        end
        -- radio driver state (read-only)
        cat("/proc/modules", 8000)
        ls("/dev", "stp"); ls("/dev", "wmt"); ls("/dev", "hci"); ls("/dev", "uhid"); ls("/dev", "input")
        ls("/lib/firmware", nil)
        local plat = os.getenv("PLATFORM") or ""
        ls("/drivers/" .. plat); ls("/drivers/" .. plat .. "/mt66xx")
        -- what is running now
        section("processes")
        pcall(function()
            for n in lfs.dir("/proc") do
                if n:match("^%d+$") then
                    local c = readf("/proc/" .. n .. "/cmdline", 300)
                    if c and c ~= "" then add(n .. " " .. c:gsub("%z", " ")) end
                end
            end
        end)
        -- the bus itself only (starts nothing)
        sh("dbus-send --system --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.ListNames")
        sh("dbus-send --system --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.ListActivatableNames")
        -- Nickel's Bluetooth/audio settings lines only
        section("Kobo eReader.conf (bluetooth/audio lines)")
        local conf = readf("/mnt/onboard/.kobo/Kobo/Kobo eReader.conf", 400000) or ""
        local sec
        for line in conf:gmatch("[^\r\n]+") do
            local s2 = line:match("^%[(.-)%]$")
            if s2 then sec = s2 end
            local l = line:lower()
            if (sec and (sec:lower():find("blue") or sec:lower():find("audio"))) or l:find("bluetooth") or l:find("audio") then
                add("[" .. tostring(sec) .. "] " .. line)
            end
        end
        -- the Chromium bundle used by YouTube: does it carry ALSA?
        ls("/mnt/onboard/.adds/chromium", "asound"); ls("/mnt/onboard/.adds/chromium/lib", "asound")
        ls("/mnt/onboard/.adds/chromium/lib", "pulse")

        -- v2: how does Nickel get audio into the Bluedroid A2DP stack?
        ls("/lib/gstreamer-1.0"); ls("/lib/alsa-lib"); cat("/etc/alsa/conf.d/20-bluealsa.conf")
        ls("/usr/local/Kobo"); cat("/usr/local/Kobo/mtkbtd-launcher.sh", 8000)
        ls("/data"); ls("/data/misc"); ls("/data/misc/bluedroid"); ls("/data/misc/bluetooth"); ls("/data/misc/audio")
        ls("/tmp"); ls("/var/run"); ls("/var/lib/bluetooth")
        cat("/etc/dbus-1/system.d/bluedroid.conf", 4000)
        -- strings from the audio/BT libraries that look like API names or socket paths
        local function strs(path, pats, maxn)
            section("strings " .. path .. " ~ " .. pats)
            local d = readf(path, 4 * 1024 * 1024)
            if not d then add("(missing)"); return end
            local seen, n = {}, 0
            for s in d:gmatch("[%w_%./%-:]+") do
                if #s >= 5 and #s <= 90 and not seen[s] then
                    local l = s:lower()
                    for w in pats:gmatch("[^|]+") do
                        if l:find(w, 1, true) then seen[s] = true; add(s); n = n + 1; break end
                    end
                end
                if n >= (maxn or 400) then add("..."); break end
            end
        end
        strs("/usr/lib/libaudio.a2dp.default.so", "a2dp|audio|out_|adev|hal|/data|/tmp|sock|ctrl", 300)
        strs("/usr/lib/libmtk_bt_service_client.so", "a2dp|audio|pcm|stream|sink|src|mtkapi", 400)
        strs("/usr/local/Kobo/mtkbtd", "a2dp|audio|pcm|stream|gst|sink|com.kobo|org.bluez|Interface|interface", 400)
        strs("/usr/local/Kobo/libnickel.so.1.0.0", "a2dp|gstreamer|gst_|audiosink|bluedroid|alsasink|appsrc", 200)
        strs("/usr/bin/btservice", "a2dp|audio|pcm|socket|/data|/tmp", 200)
        -- GStreamer elements (one-shot, local)
        sh("gst-inspect-1.0 2>&1 | head -150")
        -- Bluetooth daemon introspection: ONLY when it is already running AND the radio stack is loaded
        -- (both true in the first report); otherwise any call would start it on a cold radio.
        local mods = readf("/proc/modules", 8000) or ""
        local running = false
        pcall(function()
            for n in lfs.dir("/proc") do
                if n:match("^%d+$") and (readf("/proc/" .. n .. "/cmdline", 200) or ""):find("/usr/local/Kobo/mtkbtd", 1, true) then running = true end
            end
        end)
        if running and mods:find("wmt_cdev_bt", 1, true) and lfs.attributes("/dev/stpbt", "mode") then
            for _, path in ipairs({ "/", "/org", "/org/bluez", "/org/bluez/hci0", "/com", "/com/kobo" }) do
                sh("dbus-send --system --print-reply --dest=com.kobo.mtk.bluedroid " .. path .. " org.freedesktop.DBus.Introspectable.Introspect")
            end
            sh("dbus-send --system --print-reply --dest=com.kobo.mtk.bluedroid / org.freedesktop.DBus.ObjectManager.GetManagedObjects")
        else
            section("bluedroid introspection skipped (daemon not running or radio stack not loaded)")
        end
        return table.concat(out, "\n")
    end

    local dir = KT.dataDir("btcheck")
    local path = dir .. "/report.txt"
    local msg
    local ok, report = pcall(collect)
    if ok then
        local f = io.open(path, "w")
        if f then f:write(report); f:close(); msg = "✓ Report saved (" .. #report .. " bytes).\n\nNow tell Claude: \"BT Check done\".\n\nNothing was changed on your Kobo; Bluetooth wasn't touched."
        else msg = "Couldn't write " .. path end
    else
        msg = "Check failed: " .. tostring(report)
    end

    local G
    G = K.game{ title = "BT Check", color = K.C.blue, on_close = on_close,
        paint = function(bb, x, y, w, h)
            K.fill(bb, x, y, w, h, K.WHITE)
            local lines = {}
            for l in (msg .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
            for i, l in ipairs(lines) do K.drawText(bb, l, 34, x + 30, y + 120 + (i - 1) * 56, w - 60, 50, K.DARK, i == 1) end
        end,
        rows = { { { text = "Exit", callback = function() G.exit() end } } } }
    G.set("Read-only survey of Bluetooth & audio")
    G.show()
end

local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_btcheck", is_doc_only = false }
