-- kobotools: Updates. Over-the-air install of new and changed apps from the PC.
-- The PC runs tools/cc-bridge.py (same address + token as the Claude Code app). It publishes a
-- manifest of every app file with its SHA-1; we download only files whose hash differs, verify each
-- one, write it to "<file>.ktnew" and rename it into place (so a dropped connection never leaves a
-- half-written plugin). Also updates the launcher's app list.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_file = debug.getinfo(1, "S").source:match("^@(.*)$") or ""

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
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
    -- ENGINE START (path rules; tested by test.lua)
    -- the launcher's shell scripts and the YouTube engine's start script (repo path -> device path name);
    -- only replaced if already installed, and by rename, so a running script keeps its old copy
    local SCRIPTS = { ["kobotools/kt-launch.sh"] = true, ["kobotools/claude-apps-kbmenu.sh"] = true, ["chromium/chromium.sh"] = true }
    local SCRIPT_SRC = { ["kobotools/kt-launch.sh"] = "launcher/kt-launch.sh",
        ["kobotools/claude-apps-kbmenu.sh"] = "launcher/claude-apps-kbmenu.sh", ["chromium/chromium.sh"] = "chromium/chromium.sh" }
    -- only ever write inside our own plugin folders or the launcher's list
    local function safe(dev)
        if dev:find("%.%.") then return false end
        return dev:match("^plugins/kt_[a-z0-9]+%.koplugin/[%w_.+%-/]+$") ~= nil or dev == "kobotools/apps.txt" or SCRIPTS[dev] == true
    end
    -- install order: main.lua files after everything else, then by path
    local function installOrder(a, b)
        local am, bm = a.dev:match("/main%.lua$") and 1 or 0, b.dev:match("/main%.lua$") and 1 or 0
        if am ~= bm then return am < bm end
        return a.dev < b.dev
    end
    -- ENGINE END
    local chromium_dir = "/mnt/onboard/.adds/chromium"
    if lfs.attributes(chromium_dir, "mode") ~= "directory" then chromium_dir = nil end
    local function local_path(dev)
        local rest = dev:match("^plugins/(.+)$")
        if rest then return plugins_dir .. "/" .. rest end
        if dev == "kobotools/apps.txt" and launcher_dir then return launcher_dir .. "/apps.txt" end
        if SCRIPTS[dev] then
            local dir = dev:match("^chromium/") and chromium_dir or launcher_dir
            if dir then return dir .. "/" .. dev:match("[^/]+$") end
        end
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

    local menu, plan, install, ghItems, rebuild
    local link_st = LuaSettings:open(KT.dataDir("link") .. "/state.lua")
    local function linkItem()
        local on = link_st:readSetting("enabled") ~= false
        return { text = "Link to PC (lets the PC read logs / take screenshots): " .. (on and "ON" or "off"), callback = function()
            link_st:saveSetting("enabled", not on); link_st:flush()
            K.info("Link to PC is now " .. (on and "off" or "ON") .. ". It applies from the next app you open.", 3)
        end }
    end
    local function appName(dev)
        return dev:match("^plugins/kt_([a-z0-9]+)%.koplugin/") or (dev:match("^chromium/") and "YouTube engine")
            or (dev == "kobotools/apps.txt" and "launcher list") or "launcher"
    end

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
            table.sort(todo, installOrder)
            return { todo = todo, apps = apps, new_apps = new_apps, version = m.version,
                source = type(m.source) == "string" and m.source or nil, warning = type(m.warning) == "string" and m.warning or nil }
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
            if res.source then -- the bridge serves a git branch (cc-bridge.py --ota-ref)
                items[#items + 1] = { text = "From the PC: " .. res.source:sub(1, 60) .. (res.warning and "  (offline copy)" or "") }
            end
            items[#items + 1] = { text = "Check again", callback = check }
            for _, it in ipairs(ghItems()) do items[#items + 1] = it end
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
                            if t.dev:match("%.sh$") or t.dev == "kobotools/kt-home" then os.execute("chmod 755 '" .. t.path .. "'") end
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

    -- ---------------------------------------------------------------- update from GitHub (no PC)
    -- Downloads the repository's tarball over Wi-Fi (public repo, or private with a read-only token), unpacks it in /tmp and
    -- installs every app file and the launcher list that differs, with the same checks as above
    -- (only our own plugin folders, write to .ktnew then rename).
    local function ghRepo() return st:readSetting("gh_repo") or "thegoodduck/kobotools" end
    local function ghRef() return st:readSetting("gh_ref") or "master" end
    local GH_TMP = "/tmp/kt-ghupdate"

    local function ghToken() local t = st:readSetting("gh_token"); return t and t ~= "" and t or nil end

    -- One GET. With path: body to that file; without: body dropped. Returns code, headers or nil, err.
    local function httpGet(url, path, headers)
        local ok, code, hdrs = pcall(function()
            local http = url:match("^http://") and require("socket.http") or require("ssl.https")
            local ltn12 = require("ltn12")
            local socketutil = require("socketutil")
            local f
            if path then f = io.open(path, "wb"); if not f then error("can't write " .. path) end end
            local h = { ["User-Agent"] = "kobotools-update", ["Accept-Encoding"] = "identity" }
            for k, v in pairs(headers or {}) do h[k] = v end
            socketutil:set_timeout(20, 300)
            local r, c, rh = http.request{ url = url, method = "GET", headers = h, redirect = false,
                sink = f and ltn12.sink.file(f) or ltn12.sink.null() }
            socketutil:reset_timeout()
            if r == nil then error("network error: " .. tostring(c)) end
            return c, rh
        end)
        if not ok then pcall(function() require("socketutil"):reset_timeout() end); return nil, (tostring(code):gsub("^[^\n]-%.lua:%d+: ", "")) end
        return code, hdrs
    end

    -- Downloads the tarball to path; true or an error message.
    -- Public repo: codeload directly. With a token (private repo): the API answers with a short-lived
    -- codeload address (302), fetched without the token.
    local function download(url, path)
        local tok = ghToken()
        if tok and not st:readSetting("gh_url") then
            local c, h = httpGet("https://api.github.com/repos/" .. ghRepo() .. "/tarball/" .. ghRef(), nil,
                { Authorization = "Bearer " .. tok, Accept = "application/vnd.github+json" })
            if not c then return h end
            if c == 401 then return "GitHub refused the token (401): it may have expired. Set a new one." end
            if c == 404 then return "not found: check the branch \"" .. ghRef() .. "\" and that the token can read " .. ghRepo() .. "." end
            local loc = type(h) == "table" and (h.location or h.Location)
            if not loc or (c ~= 302 and c ~= 301 and c ~= 307) then return "GitHub answered HTTP " .. tostring(c) end
            url = loc
        end
        local c, err
        for _ = 1, 4 do -- follow a few redirects (mirrors, renamed repositories)
            c, err = httpGet(url, path)
            if not c then return err end
            local loc = (c == 301 or c == 302 or c == 307 or c == 308) and type(err) == "table" and (err.location or err.Location)
            if not loc then break end
            url = loc
        end
        if c == 404 then
            return tok and ("not found (HTTP 404) for branch \"" .. ghRef() .. "\".")
                or ("not found: the repository is private (or the branch \"" .. ghRef() .. "\" doesn't exist). Make it public on GitHub, or set a GitHub token below.")
        end
        if c ~= 200 then return "HTTP " .. tostring(c) end
        return true
    end

    -- every file under dir (relative paths)
    local function walk(dir, rel, out)
        for name in lfs.dir(dir) do
            if name ~= "." and name ~= ".." then
                local p, r = dir .. "/" .. name, rel and (rel .. "/" .. name) or name
                local mode = lfs.attributes(p, "mode")
                if mode == "directory" then walk(p, r, out) elseif mode == "file" then out[#out + 1] = r end
            end
        end
        return out
    end

    local function ghUpdate()
        -- gh_url (optional, for a mirror): any http(s) address of a .tar.gz of the repository
        local url = st:readSetting("gh_url") or ("https://codeload.github.com/" .. ghRepo() .. "/tar.gz/" .. ghRef())
        K.work("Downloading " .. ghRepo() .. " (" .. ghRef() .. ")…", function()
            os.execute("rm -rf " .. GH_TMP .. " && mkdir -p " .. GH_TMP)
            local res = download(url, GH_TMP .. "/src.tgz")
            if res ~= true then return nil, res end
            os.execute("cd " .. GH_TMP .. " && tar xzf src.tgz && rm -f src.tgz")
            local top
            for name in lfs.dir(GH_TMP) do
                if name ~= "." and name ~= ".." and lfs.attributes(GH_TMP .. "/" .. name, "mode") == "directory" then top = GH_TMP .. "/" .. name end
            end
            if not top or lfs.attributes(top .. "/apps", "mode") ~= "directory" then
                os.execute("rm -rf " .. GH_TMP)
                return nil, "could not unpack the download (or it isn't kobotools)"
            end
            -- what would change
            local todo = {}
            local function consider(src, dev)
                local lp = safe(dev) and local_path(dev)
                if not lp then return end
                local f = io.open(src, "rb"); if not f then return end
                local data = f:read("*a"); f:close()
                local sum = sha2.sha1(data)
                if localSha(lp) ~= sum then todo[#todo + 1] = { path = lp, data = data, sha1 = sum, dev = dev } end
            end
            for name in lfs.dir(top .. "/apps") do
                if name:match("^kt_[a-z0-9]+%.koplugin$") then
                    for _, r in ipairs(walk(top .. "/apps/" .. name, nil, {})) do consider(top .. "/apps/" .. name .. "/" .. r, "plugins/" .. name .. "/" .. r) end
                end
            end
            consider(top .. "/apps.txt", "kobotools/apps.txt")
            for dev, src in pairs(SCRIPT_SRC) do
                local lp = local_path(dev)
                if lp and lfs.attributes(lp, "mode") == "file" then consider(top .. "/" .. src, dev) end
            end
            -- the launcher program itself (prebuilt for the Kobo): staged as kt-home.new; the session
            -- script self-tests it and swaps it in next time the launcher shows (old one kept as kt-home.old)
            if launcher_dir and lfs.attributes(launcher_dir .. "/kt-home", "mode") == "file" then
                local f = io.open(top .. "/launcher/bin/kt-home", "rb")
                if f then
                    local data = f:read("*a"); f:close()
                    local sum = sha2.sha1(data)
                    local d = launcher_dir .. "/kt-home"
                    if #data > 100000 and data:sub(1, 4) == "\127ELF" and localSha(d) ~= sum and localSha(d .. ".new") ~= sum
                        and localSha(d .. ".bad") ~= sum then
                        todo[#todo + 1] = { path = d .. ".new", data = data, sha1 = sum, dev = "kobotools/kt-home" }
                    end
                end
            end
            -- install (every main.lua last: a stub main.lua must never arrive before its app.lua)
            table.sort(todo, installOrder)
            local done, failed, apps = 0, {}, {}
            for _, t in ipairs(todo) do
                util.makePath((t.path:match("^(.*)/[^/]*$")))
                local tmp = t.path .. ".ktnew"
                local f = io.open(tmp, "wb")
                local okw = f and f:write(t.data)
                if f then f:close() end
                if okw and os.rename(tmp, t.path) then
                    if t.dev:match("%.sh$") or t.dev == "kobotools/kt-home" then os.execute("chmod 755 '" .. t.path .. "'") end
                    local a = lfs.attributes(t.path)
                    hashes[t.path] = { size = a and a.size, mod = a and a.modification, sha1 = t.sha1 }
                    done = done + 1
                    apps[appName(t.dev)] = true
                else
                    os.remove(tmp); failed[#failed + 1] = t.dev
                end
            end
            os.execute("rm -rf " .. GH_TMP)
            -- the tarball's folder is "<owner>-<repo>-<commit>": remember it, so "What's new" can mark what's newer
            local sha = top:match("%-(%x+)$")
            if sha and #failed == 0 then st:saveSetting("gh_sha", sha) end
            st:saveSetting("hashes", hashes); st:saveSetting("last", os.date("%Y-%m-%d %H:%M") .. " (GitHub " .. ghRef() .. ")"); st:flush()
            os.execute("sync")
            local names = {}
            for a in pairs(apps) do names[#names + 1] = a end
            table.sort(names)
            local kthome = false
            for _, t in ipairs(todo) do if t.dev == "kobotools/kt-home" and hashes[t.path] then kthome = true end end
            return { done = done, failed = failed, names = names, kthome = kthome }
        end, function(r, err)
            if not r then return K.info("Update from GitHub failed: " .. tostring(err), 8) end
            local msg
            if r.done == 0 and #r.failed == 0 then msg = "Everything is already up to date with " .. ghRepo() .. " (" .. ghRef() .. ")."
            else
                msg = string.format("Installed %d file%s", r.done, r.done == 1 and "" or "s")
                    .. (#r.names > 0 and (" in: " .. table.concat(r.names, ", ", 1, math.min(#r.names, 40)) .. (#r.names > 40 and " …" or "")) or "") .. "."
                if #r.failed > 0 then msg = msg .. "\n\nFailed (" .. #r.failed .. "):\n" .. table.concat(r.failed, "\n", 1, math.min(#r.failed, 12)) end
                msg = msg .. "\n\nClose Updates to go back to the launcher: new apps appear there, and every app starts with its new version."
                if r.kthome then msg = msg .. "\n\nThe launcher program itself was updated too: it checks itself and takes over the next time you start Claude Apps from the Kobo menu (the old one is kept and comes back if the new one fails)." end
            end
            K.viewer("Updates", msg)
        end)
    end
    -- Recent commit messages of the chosen branch (what an update would bring).
    local function ghNews()
        K.work("Asking GitHub what's new on " .. ghRef() .. "…", function()
            local path = "/tmp/kt-ghupdate-news.json"
            local h = { Accept = "application/vnd.github+json" }
            local tok = ghToken()
            if tok then h.Authorization = "Bearer " .. tok end
            local base = st:readSetting("gh_api") or "https://api.github.com"
            local c, err = httpGet(base .. "/repos/" .. ghRepo() .. "/commits?per_page=20&sha=" .. K.urlencode(ghRef()), path, h)
            if not c then return nil, err end
            local f = io.open(path, "rb"); local body = f and f:read("*a") or ""; if f then f:close() end
            os.remove(path)
            if c == 401 then return nil, "GitHub refused the token (401): it may have expired." end
            if c == 404 or c == 422 then return nil, tok and ("branch \"" .. ghRef() .. "\" not found, or the token can't read " .. ghRepo() .. ".")
                or "not found: the repository is private (or the branch doesn't exist). Make it public, or set a GitHub token." end
            if c == 403 then return nil, "GitHub is rate-limiting this network (HTTP 403). Try again in an hour, or set a token." end
            if c ~= 200 then return nil, "GitHub answered HTTP " .. tostring(c) end
            local ok, list = pcall(json.decode, body)
            if not ok or type(list) ~= "table" then return nil, "GitHub's answer didn't make sense." end
            local lines, last, have = {}, st:readSetting("last"), st:readSetting("gh_sha")
            local fresh, reached = 0, false
            for _, it in ipairs(list) do
                local sha = type(it) == "table" and type(it.sha) == "string" and it.sha or ""
                if have and sha ~= "" and sha:sub(1, #have) == have then
                    reached = true
                    if #lines > 0 then lines[#lines + 1] = "— installed on this Kobo: —" end
                end
                local cm = type(it) == "table" and type(it.commit) == "table" and it.commit or {}
                local msg = tostring(type(cm.message) == "string" and cm.message or ""):match("^[^\n]*") or ""
                local date = type(cm.author) == "table" and type(cm.author.date) == "string" and cm.author.date or ""
                date = date:match("^(%d+%-%d+%-%d+)") or ""
                if msg ~= "" then
                    local new = have and not reached
                    if new then fresh = fresh + 1 end
                    lines[#lines + 1] = (new and "● NEW  " or "• ") .. (date ~= "" and (date .. "  ") or "") .. msg
                end
            end
            if #lines == 0 then return nil, "no commits found on " .. ghRef() .. "." end
            local head = ""
            if have then
                head = (not reached and fresh > 0) and ("More than " .. fresh .. " changes since your last update.\n\n")
                    or fresh == 0 and "You're up to date.\n\n"
                    or (fresh .. " new change" .. (fresh == 1 and "" or "s") .. " since your last update.\n\n")
            end
            return head .. table.concat(lines, "\n\n") .. (last and ("\n\n— Last installed: " .. tostring(last)) or "")
        end, function(r, err)
            if not r then return K.info("Couldn't read what's new: " .. tostring(err), 8) end
            K.viewer("What's new on " .. ghRef(), r)
        end)
    end
    -- GET a GitHub API path, decoded; nil + a readable error
    local function ghApi(path)
        local tmp = "/tmp/kt-ghupdate-api.json"
        local h = { Accept = "application/vnd.github+json" }
        local tok = ghToken()
        if tok then h.Authorization = "Bearer " .. tok end
        local base = st:readSetting("gh_api") or "https://api.github.com"
        local c, err = httpGet(base .. path, tmp, h)
        if not c then return nil, err end
        local f = io.open(tmp, "rb"); local body = f and f:read("*a") or ""; if f then f:close() end
        os.remove(tmp)
        if c == 401 then return nil, "GitHub refused the token (401): it may have expired." end
        if c == 404 then return nil, "not found: the repository is private, or the name is wrong. Make it public, or set a GitHub token." end
        if c == 403 then return nil, "GitHub is rate-limiting this network (HTTP 403). Try again in an hour, or set a token." end
        if c ~= 200 then return nil, "GitHub answered HTTP " .. tostring(c) end
        local ok, data = pcall(json.decode, body)
        if not ok or type(data) ~= "table" then return nil, "GitHub's answer didn't make sense." end
        return data
    end
    local function setRef(t)
        t = tostring(t or ""):gsub("%s", "")
        if t == "" or not t:match("^[%w%._/%-]+$") or t:find("%.%.") then return K.info("That isn't a branch name.") end
        st:saveSetting("gh_ref", t); st:flush()
        K.info("Branch set to " .. t .. ".", 2)
        if rebuild then rebuild() end
    end
    -- pick a branch from the repository's list (typing one stays possible)
    local function pickBranch()
        local function typeIt() K.input("GitHub branch or tag", "master", setRef, ghRef()) end
        K.work("Asking GitHub for the branches…", function() return ghApi("/repos/" .. ghRepo() .. "/branches?per_page=100") end, function(list, err)
            if not list then K.info("Couldn't list branches: " .. tostring(err) .. "\n\nYou can type the name instead.", 6); return typeIt() end
            local names = {}
            for _, b in ipairs(list) do if type(b) == "table" and type(b.name) == "string" then names[#names + 1] = b.name end end
            table.sort(names, function(a, b)
                -- the default branches first, then the rest by name
                local function rank(n) return (n == "master" or n == "main") and 0 or 1 end
                if rank(a) ~= rank(b) then return rank(a) < rank(b) end
                return a < b
            end)
            local opts = {}
            for i, n in ipairs(names) do opts[i] = (n == ghRef() and "✓ " or "") .. n end
            opts[#opts + 1] = "Type a branch or tag name…"
            K.choose("Install from which branch?", opts, function(i)
                if names[i] then setRef(names[i]) else typeIt() end
            end)
        end)
    end
    -- ---------------------------------------------------------------- Chromium engine (GitHub Releases, no PC)
    -- The bundle (~210 MB unpacked) can't live in git. tools/release-chromium.sh on the PC publishes it as a
    -- GitHub release tagged "chromium-<version>" with two assets: kt-chromium.json (version, size, sha256) and
    -- kt-chromium.tar.gz. Here: find the newest such release, check free space, stream the tarball to the user
    -- partition while hashing it (never whole in RAM), unpack into a staging folder, check it, then swap folders
    -- by rename. The old engine stays in place until the new one is complete; fonts the user added are kept.
    local ADDS = "/mnt/onboard/.adds"
    local CR_DIR, CR_STAGE, CR_OLD = ADDS .. "/chromium", ADDS .. "/chromium.ktnew", ADDS .. "/chromium.ktold"
    local CR_PART = ADDS .. "/kt-chromium.tar.gz.part"
    local function crAvailable() return lfs.attributes(ADDS, "mode") == "directory" end
    local function crInstalled()
        if lfs.attributes(CR_DIR .. "/chromium-headless-shell", "mode") ~= "file" then return nil end
        local f = io.open(CR_DIR .. "/BUNDLE_VERSION", "r")
        local v = f and f:read("*l")
        if f then f:close() end
        return v and v ~= "" and v or "unknown (installed from the PC)"
    end
    local function sh(cmd)
        local rc = os.execute(cmd)
        return rc == 0 or rc == true
    end
    local function cleanup()
        sh("rm -rf '" .. CR_STAGE .. "' '" .. CR_PART .. "'")
    end

    -- GET with redirects. The first hop carries `headers`; redirected hops don't (signed asset URLs refuse extra
    -- auth). newSink() is called per hop, so a redirect's body never ends up in the result. -> code | nil, err
    local function crRequest(url, headers, newSink, total_timeout)
        local h = headers
        for _ = 1, 6 do
            local ok, code, rh = pcall(function()
                local http = url:match("^http://") and require("socket.http") or require("ssl.https")
                local socketutil = require("socketutil")
                local hh = { ["User-Agent"] = "kobotools-update", ["Accept-Encoding"] = "identity" }
                for k, v in pairs(h or {}) do hh[k] = v end
                socketutil:set_timeout(30, total_timeout or 60)
                local r, c, rhh = http.request{ url = url, method = "GET", headers = hh, redirect = false, sink = newSink() }
                socketutil:reset_timeout()
                if r == nil then error("network error: " .. tostring(c)) end
                return c, rhh
            end)
            if not ok then
                pcall(function() require("socketutil"):reset_timeout() end)
                return nil, (tostring(code):gsub("^[^\n]-%.lua:%d+: ", ""))
            end
            local loc = (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and type(rh) == "table"
                and (rh.location or rh.Location)
            if not loc then return code end
            url, h = loc, nil
        end
        return nil, "too many redirects"
    end
    -- an asset of a release: the API address (works for private repos with the token) or the public one
    local function assetRequest(asset, newSink, total_timeout)
        local tok = ghToken()
        if tok then
            return crRequest(asset.url, { Authorization = "Bearer " .. tok, Accept = "application/octet-stream" }, newSink, total_timeout)
        end
        return crRequest(asset.browser_download_url, nil, newSink, total_timeout)
    end

    -- like K.work, but fn(progress) can replace the message while it runs
    local function crWork(first, fn, done)
        local InfoMessage = require("ui/widget/infomessage")
        local function go()
            local msg = InfoMessage:new{ text = first }
            UIManager:show(msg); UIManager:forceRePaint()
            local function progress(text)
                UIManager:close(msg)
                msg = InfoMessage:new{ text = text }
                UIManager:show(msg); UIManager:forceRePaint()
            end
            local ok, a, b = pcall(fn, progress)
            UIManager:close(msg); UIManager:forceRePaint()
            if not ok then a, b = nil, (tostring(a):gsub("^[^\n]-%.lua:%d+: ", "")) end
            done(a, b)
        end
        local okn, NetworkMgr = pcall(require, "ui/network/manager")
        if okn and NetworkMgr and NetworkMgr.runWhenOnline then NetworkMgr:runWhenOnline(go) else go() end
    end

    local function mb(n) return string.format("%.0f MB", (tonumber(n) or 0) / 1048576) end

    -- newest "chromium-*" release and its manifest -> { tag, manifest, tgz } | nil, err
    local function crFind()
        local list, err = ghApi("/repos/" .. ghRepo() .. "/releases?per_page=30")
        if not list then return nil, err end
        for _, rel in ipairs(list) do
            if type(rel) == "table" and type(rel.tag_name) == "string" and rel.tag_name:match("^chromium%-")
                and rel.draft ~= true and rel.prerelease ~= true and type(rel.assets) == "table" then
                local jasset, tasset
                for _, a in ipairs(rel.assets) do
                    if type(a) == "table" and a.name == "kt-chromium.json" then jasset = a end
                    if type(a) == "table" and a.name == "kt-chromium.tar.gz" then tasset = a end
                end
                if jasset and tasset then
                    local parts = {}
                    local code, e = assetRequest(jasset, function() parts = {}; return require("ltn12").sink.table(parts) end, 60)
                    if not code then return nil, e end
                    if code ~= 200 then return nil, "manifest download answered HTTP " .. tostring(code) end
                    local ok, m = pcall(json.decode, table.concat(parts))
                    if not ok or type(m) ~= "table" or m.format ~= 1 or type(m.version) ~= "string"
                        or type(m.sha256) ~= "string" or not m.sha256:match("^%x+$") or #m.sha256 ~= 64
                        or type(m.size) ~= "number" or type(m.unpacked_bytes) ~= "number" then
                        return nil, "the release " .. rel.tag_name .. " has a manifest this version of Updates doesn't understand."
                    end
                    if type(tasset.size) == "number" and tasset.size ~= m.size then
                        return nil, "the release's tarball size doesn't match its manifest."
                    end
                    return { tag = rel.tag_name, manifest = m, tgz = tasset }
                end
            end
        end
        return nil, "no Chromium release on " .. ghRepo() .. " yet (the PC publishes one with tools/release-chromium.sh)."
    end

    local function crInstall(found)
        local m = found.manifest
        crWork("Preparing…", function(progress)
            local need = m.size + m.unpacked_bytes + 32 * 1048576
            local okdf, _, free = pcall(function() return require("ffi/util").df(ADDS) end)
            if okdf and free and free < need then
                return nil, "not enough free space: needs " .. mb(need) .. ", the Kobo has " .. mb(free) .. " free."
            end
            cleanup()
            -- 1. download, hashing on the way
            local digest, got, next_note = nil, 0, 0
            local fh
            local code, err = assetRequest(found.tgz, function()
                if fh then fh:close() end
                fh = assert(io.open(CR_PART, "wb"))
                digest, got, next_note = sha2.sha256(), 0, 0
                return function(chunk, e)
                    if chunk == nil then return 1 end -- end of body (the file is closed below)
                    local okw, werr = fh:write(chunk)
                    if not okw then return nil, "write failed: " .. tostring(werr) end
                    digest(chunk)
                    got = got + #chunk
                    if got >= next_note then
                        next_note = got + 4 * 1048576
                        progress(string.format("Downloading Chromium %s…\n%s of %s", m.version, mb(got), mb(m.size)))
                    end
                    return 1
                end
            end, 3600)
            if fh then fh:close() end
            if not code then cleanup(); return nil, "download failed: " .. tostring(err) end
            if code ~= 200 then cleanup(); return nil, "download answered HTTP " .. tostring(code) end
            if got ~= m.size then cleanup(); return nil, "download incomplete (" .. mb(got) .. " of " .. mb(m.size) .. ")." end
            if digest() ~= m.sha256:lower() then cleanup(); return nil, "the download is corrupt (SHA-256 mismatch). Nothing was changed." end
            -- 2. unpack next to the old engine
            progress("Unpacking Chromium " .. m.version .. "…\n(about a minute)")
            if not (sh("mkdir -p '" .. CR_STAGE .. "'") and sh("tar -xzf '" .. CR_PART .. "' -C '" .. CR_STAGE .. "'")) then
                cleanup(); return nil, "unpacking failed (full storage?). Nothing was changed."
            end
            os.remove(CR_PART)
            local new = CR_STAGE .. "/chromium"
            -- 3. check it is complete and what the manifest says
            local files, bytes = walk(new, nil, {}), 0
            for _, r in ipairs(files) do bytes = bytes + (lfs.attributes(new .. "/" .. r, "size") or 0) end
            local f = io.open(new .. "/chromium-headless-shell", "rb")
            local magic = f and f:read(4)
            if f then f:close() end
            local vf = io.open(new .. "/BUNDLE_VERSION", "r")
            local ver = vf and vf:read("*l")
            if vf then vf:close() end
            if magic ~= "\127ELF" or lfs.attributes(new .. "/lib/ld-linux-armhf.so.3", "mode") ~= "file"
                or lfs.attributes(new .. "/chromium.sh", "mode") ~= "file" or ver ~= m.version
                or (type(m.files) == "number" and #files ~= m.files) or bytes ~= m.unpacked_bytes then
                cleanup(); return nil, "the unpacked engine is incomplete or doesn't match its release. Nothing was changed."
            end
            -- 4. keep fonts the user dropped into the old engine
            if lfs.attributes(CR_DIR .. "/fonts", "mode") == "directory" then
                for name in lfs.dir(CR_DIR .. "/fonts") do
                    if name ~= "." and name ~= ".." and not lfs.attributes(new .. "/fonts/" .. name)
                        and lfs.attributes(CR_DIR .. "/fonts/" .. name, "mode") == "file" and not name:find("'") then
                        sh("cp '" .. CR_DIR .. "/fonts/" .. name .. "' '" .. new .. "/fonts/'")
                    end
                end
            end
            -- 5. swap: old -> .ktold, new -> chromium (put the old one back if that fails)
            sh("rm -rf '" .. CR_OLD .. "'")
            local had_old = lfs.attributes(CR_DIR, "mode") == "directory"
            if had_old and not os.rename(CR_DIR, CR_OLD) then
                cleanup(); return nil, "couldn't move the old engine aside (is Chromium or YouTube still running?)."
            end
            if not os.rename(new, CR_DIR) then
                if had_old then os.rename(CR_OLD, CR_DIR) end
                cleanup(); return nil, "couldn't put the new engine in place; the old one is back."
            end
            progress("Removing the old engine…")
            sh("rm -rf '" .. CR_OLD .. "'")
            cleanup()
            sh("sync")
            return { version = m.version, was = had_old }
        end, function(r, err)
            if not r then return K.info("Chromium update failed: " .. tostring(err), 10) end
            K.viewer("Updates", "Chromium engine " .. r.version .. " is installed" .. (r.was and " (the old one was removed)" or "")
                .. ".\n\nChromium and YouTube use it the next time they start. The first start after an update can take a minute.")
            if rebuild then rebuild() end
        end)
    end

    local function crCheck()
        if not crAvailable() then return K.info("The Chromium engine can only be installed on the Kobo.") end
        K.work("Asking GitHub for the newest Chromium engine…", crFind, function(found, err)
            if not found then return K.info("Couldn't check for Chromium: " .. tostring(err), 8) end
            local m, have = found.manifest, crInstalled()
            local okdf, _, free = pcall(function() return require("ffi/util").df(ADDS) end)
            local text = string.format("Chromium engine %s%s\nDownload %s, %s on the Kobo.\nInstalled: %s%s",
                m.version, m.chromium and (" (Chromium " .. tostring(m.chromium) .. ")") or "", mb(m.size), mb(m.unpacked_bytes),
                have or "not installed", (okdf and free) and ("\nFree space: " .. mb(free)) or "")
            if have == m.version then
                K.confirm(text .. "\n\nThis version is already installed. Reinstall it?", function() crInstall(found) end, "Reinstall")
            else
                K.confirm(text .. "\n\nDownloading takes a few minutes on Wi-Fi; keep the Kobo awake. The old engine stays until the new one is complete.",
                    function() crInstall(found) end, "Install")
            end
        end)
    end

    ghItems = function()
        local items = {
            { text = "What's new on GitHub (" .. ghRef() .. ")", callback = ghNews },
            { text = "⇩ Update from GitHub: " .. ghRepo() .. " @ " .. ghRef(), callback = function()
                K.confirm("Download " .. ghRepo() .. " (" .. ghRef() .. ", about 2 MB) and install every changed app?", ghUpdate)
            end },
            { text = "GitHub branch: " .. ghRef() .. "  (tap to change)", callback = pickBranch },
            { text = "GitHub token (private repo only): " .. (ghToken() and "set" or "not set"), callback = function()
                K.input("GitHub token (read-only, Contents: read). Empty = none", "", function(t)
                    t = tostring(t or ""):gsub("%s", "")
                    if t ~= "" and not t:match("^[%w_]+$") then return K.info("That doesn't look like a GitHub token.") end
                    if t ~= "" then st:saveSetting("gh_token", t) else st:delSetting("gh_token") end; st:flush()
                    K.info(t ~= "" and "Token saved on this Kobo." or "Token removed.", 2)
                    if rebuild then rebuild() end
                end)
            end },
        }
        if crAvailable() then
            items[#items + 1] = { text = "Chromium engine: " .. (crInstalled() or "not installed") .. "  (check GitHub)", callback = crCheck }
        end
        return items
    end

    local function allItems()
        local items = ghItems()
        table.insert(items, { text = "Check the PC for updates (cc-bridge)", callback = check })
        table.insert(items, { text = "Last install: " .. (st:readSetting("last") or "never") })
        table.insert(items, linkItem())
        return items
    end
    rebuild = function() if menu then K.refill(menu, "Updates", allItems()) end end
    menu = K.menu{ title = "Updates", items = allItems(), on_close = on_close }
    -- only ask the PC on its own if a PC is set up; otherwise GitHub is the way
    if bridge() then UIManager:scheduleIn(0.5, check) end
end

return __kt_app
