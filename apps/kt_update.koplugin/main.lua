-- kobotools: Updates. Over-the-air install of new and changed apps from the PC.
-- The PC runs tools/cc-bridge.py (same address + token as the Claude Code app). It publishes a
-- manifest of every app file with its SHA-1; we download only files whose hash differs, verify each
-- one, write it to "<file>.ktnew" and rename it into place (so a dropped connection never leaves a
-- half-written plugin). Also updates the launcher's app list.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_file = debug.getinfo(1, "S").source:match("^@(.*)$") or ""

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.update = function(on_close)
    local KT = package.loaded["kt_common"]
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local LuaSettings = require("luasettings")
    local lfs = require("libs/libkoreader-lfs")
    local util = require("util")
    local sha2 = require("ffi/sha2")
    local json = require("rapidjson")

    -- where things live on the device
    local plugins_dir = plugin_file:match("^(.*)/kt_update%.koplugin/[^/]*$")
    if not plugins_dir or plugins_dir == "" then plugins_dir = "plugins" end
    local launcher_dir = (os.getenv("KT_HOME_LOG") or ""):match("^(.*)/[^/]*$") or "/mnt/onboard/.adds/kobotools"
    if lfs.attributes(launcher_dir, "mode") ~= "directory" then launcher_dir = nil end

    local st = LuaSettings:open(KT.dataDir("update") .. "/state.lua")
    local hashes = st:readSetting("hashes") or {} -- device path -> { size, mod, sha1 }

    local function bridge()
        local cc = LuaSettings:open(KT.dataDir("ccremote") .. "/settings.lua"):readSetting("bridge")
        if not cc or (cc.host or "") == "" or (cc.token or "") == "" then return nil end
        return cc
    end
    local function local_path(dev)
        local rest = dev:match("^plugins/(.+)$")
        if rest then return plugins_dir .. "/" .. rest end
        if dev == "kobotools/apps.txt" and launcher_dir then return launcher_dir .. "/apps.txt" end
    end
    -- only ever write inside our own plugin folders or the launcher's list
    local function safe(dev)
        if dev:find("%.%.") then return false end
        return dev:match("^plugins/kt_[a-z0-9]+%.koplugin/[%w_.+%-/]+$") ~= nil or dev == "kobotools/apps.txt"
    end
    local function localSha(path)
        local a = lfs.attributes(path)
        if not a or a.mode ~= "file" then return nil end
        local h = hashes[path]
        if h and h.size == a.size and h.mod == a.modification then return h.sha1, a.size end
        local f = io.open(path, "rb")
        if not f then return nil end
        local data = f:read("*a"); f:close()
        local sum = sha2.sha1(data)
        hashes[path] = { size = a.size, mod = a.modification, sha1 = sum }
        return sum, a.size
    end
    local function get(cc, path)
        return K.fetch(string.format("http://%s:%d%s", cc.host, tonumber(cc.port) or 8765, path),
            { Authorization = "Bearer " .. cc.token })
    end

    local menu, plan, install
    local link_st = LuaSettings:open(KT.dataDir("link") .. "/state.lua")
    local function linkItem()
        local on = link_st:readSetting("enabled") ~= false
        return { text = "Link to PC (lets the PC read logs / take screenshots): " .. (on and "ON" or "off"), callback = function()
            link_st:saveSetting("enabled", not on); link_st:flush()
            K.info("Link to PC is now " .. (on and "off" or "ON") .. ". It applies from the next app you open.", 3)
        end }
    end
    local function appName(dev) return dev:match("^plugins/kt_([a-z0-9]+)%.koplugin/") or "launcher list" end

    local function check()
        local cc = bridge()
        if not cc then
            return K.viewer("Updates", "Set up the bridge first: open the Claude Code app → Settings and enter the PC's address and token (or run  python3 tools/cc-bridge.py --kobo <mount>  once with the Kobo plugged in).\n\nOn the PC the bridge must be running:  python3 tools/cc-bridge.py")
        end
        K.work("Checking for updates…", function()
            local body, err = get(cc, "/api/ota/manifest")
            if not body then return nil, err end
            local ok, m = pcall(json.decode, body)
            if not ok or type(m) ~= "table" or type(m.files) ~= "table" then return nil, "bad answer from the PC (is cc-bridge up to date?)" end
            local todo, apps, new_apps = {}, {}, {}
            for dev, info in pairs(m.files) do
                local lp = safe(dev) and local_path(dev)
                if lp then
                    local sum = localSha(lp)
                    if sum ~= info.sha1 then
                        todo[#todo + 1] = { dev = dev, path = lp, sha1 = info.sha1, size = info.size, new = sum == nil }
                        local a = appName(dev)
                        apps[a] = (apps[a] or 0) + 1
                        if a ~= "launcher list" and not lfs.attributes(plugins_dir .. "/kt_" .. a .. ".koplugin", "mode") then new_apps[a] = true end
                    end
                end
            end
            st:saveSetting("hashes", hashes); st:flush()
            table.sort(todo, function(a, b) return a.dev < b.dev end)
            return { todo = todo, apps = apps, new_apps = new_apps, version = m.version }
        end, function(res, err)
            if not res then return K.info("Can't reach the PC: " .. tostring(err) .. "\n\nIs cc-bridge running and the Kobo on the same Wi-Fi?", 6) end
            plan = res
            local items = {}
            local names = {}
            for a in pairs(res.apps) do names[#names + 1] = a end
            table.sort(names)
            if #res.todo == 0 then
                items[1] = { text = "✓ Everything is up to date (" .. res.version .. ")" }
            else
                local bytes = 0
                for _, t in ipairs(res.todo) do bytes = bytes + (t.size or 0) end
                items[1] = { text = string.format("▶ Install %d file%s in %d app%s (%.1f MB)", #res.todo, #res.todo == 1 and "" or "s",
                    #names, #names == 1 and "" or "s", bytes / 1048576), callback = function() install() end }
                for _, a in ipairs(names) do
                    items[#items + 1] = { text = (res.new_apps[a] and "★ new: " or "↻ ") .. a, mandatory = res.apps[a] .. " file" .. (res.apps[a] == 1 and "" or "s") }
                end
            end
            items[#items + 1] = { text = "Check again", callback = check }
            items[#items + 1] = linkItem()
            K.refill(menu, "Updates", items)
        end)
    end

    install = function()
        local cc = bridge()
        if not plan or not cc then return end
        K.work("Installing " .. #plan.todo .. " files…", function()
            local done, failed = 0, {}
            for _, t in ipairs(plan.todo) do
                local data, err = get(cc, "/api/ota/file?path=" .. K.urlencode(t.dev))
                if data and sha2.sha1(data) ~= t.sha1 then data, err = nil, "checksum mismatch" end
                if data then
                    util.makePath((t.path:match("^(.*)/[^/]*$")))
                    local tmp = t.path .. ".ktnew"
                    local f = io.open(tmp, "wb")
                    if f then
                        local okw = f:write(data)
                        f:close()
                        if okw and os.rename(tmp, t.path) then
                            local a = lfs.attributes(t.path)
                            hashes[t.path] = { size = a and a.size, mod = a and a.modification, sha1 = t.sha1 }
                            done = done + 1
                        else os.remove(tmp); failed[#failed + 1] = t.dev .. " (write failed)" end
                    else failed[#failed + 1] = t.dev .. " (can't write)" end
                else failed[#failed + 1] = t.dev .. " (" .. tostring(err) .. ")" end
            end
            st:saveSetting("hashes", hashes); st:saveSetting("last", os.date("%Y-%m-%d %H:%M")); st:flush()
            os.execute("sync")
            return { done = done, failed = failed }
        end, function(r)
            plan = nil
            local msg = string.format("Installed %d file%s.", r.done, r.done == 1 and "" or "s")
            if #r.failed > 0 then msg = msg .. "\n\nFailed (" .. #r.failed .. "):\n" .. table.concat(r.failed, "\n", 1, math.min(#r.failed, 12)) end
            msg = msg .. "\n\nClose Updates to go back to the launcher: new apps appear there, and every app starts with its new version."
            K.viewer("Updates", msg)
            check()
        end)
    end

    menu = K.menu{ title = "Updates", items = {
        { text = "Check for updates", callback = check },
        { text = "Last install: " .. (st:readSetting("last") or "never") },
        linkItem(),
    }, on_close = on_close }
    UIManager:scheduleIn(0.5, check)
end

return WidgetContainer:extend{ name = "kt_update", is_doc_only = false }
