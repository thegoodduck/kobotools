-- Find an App: search all kobotools apps by words in their name or description, browse by category,
-- or let it pick one at random. The chosen app opens in this same session; closing it comes back here.
local WidgetContainer = require("ui/widget/container/widgetcontainer")

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.findapp = function(on_close)
    local K = require("ktkit")
    local KT = package.loaded["kt_common"]
    local UIManager = require("ui/uimanager")
    local LuaSettings = require("luasettings")
    local lfs = require("libs/libkoreader-lfs")

    local st = LuaSettings:open(KT.dataDir("findapp") .. "/state.lua")

    -- the launcher's list: name|Label|description|category
    local function readList()
        local dirs = {}
        local log = os.getenv("KT_HOME_LOG")
        if log then dirs[#dirs + 1] = log:match("^(.*)/[^/]*$") end
        dirs[#dirs + 1] = "/mnt/onboard/.adds/kobotools"
        local src = debug.getinfo(1, "S").source:gsub("^@", "")
        local plugins = src:match("^(.*)/kt_findapp%.koplugin/")
        if plugins then dirs[#dirs + 1] = plugins .. "/.." end
        for _, d in ipairs(dirs) do
            local f = d and io.open(d .. "/apps.txt", "r")
            if f then
                local list = {}
                for line in f:lines() do
                    local n, l, ds, c = line:match("^([a-z0-9]+)|([^|]*)|([^|]*)|([^|]*)")
                    if n and n ~= "findapp" and _G.KT_APPS[n] then
                        list[#list + 1] = { name = n, label = l, desc = ds, cat = (c or ""):gsub("%s+$", "") }
                    end
                end
                f:close()
                if #list > 0 then return list end
            end
        end
        -- no list: every registered app, by its internal name
        local list = {}
        for n in pairs(_G.KT_APPS) do
            if n ~= "findapp" and n ~= "hello" then list[#list + 1] = { name = n, label = n, desc = "", cat = "Apps" } end
        end
        return list
    end
    local apps = readList()
    table.sort(apps, function(a, b) return a.label:lower() < b.label:lower() end)

    local menu -- the one finder menu, refilled in place
    local open, home, askSearch

    local function remember(name)
        local r = st:readSetting("recent") or {}
        for i = #r, 1, -1 do if r[i] == name then table.remove(r, i) end end
        table.insert(r, 1, name)
        while #r > 12 do table.remove(r) end
        st:saveSetting("recent", r); st:flush()
    end
    local function byName(n) for _, a in ipairs(apps) do if a.name == n then return a end end end

    local function item(a)
        return { text = a.label .. "  —  " .. a.desc, mandatory = a.cat,
            callback = function() open(a) end,
            hold_callback = function() K.info(a.label .. "\n\n" .. a.desc .. "\n\n" .. a.cat .. " · " .. a.name, 6) end }
    end

    -- every word must appear in the label, description, category or name; label hits rank first
    local function search(q)
        q = tostring(q or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        if q == "" then return end
        st:saveSetting("last", q); st:flush()
        local words = {}
        for w in q:gmatch("%S+") do words[#words + 1] = w end
        local hits = {}
        for _, a in ipairs(apps) do
            local label, hay = a.label:lower(), (a.label .. " " .. a.desc .. " " .. a.cat .. " " .. a.name):lower()
            local score, ok = 0, true
            for _, w in ipairs(words) do
                local p = hay:find(w, 1, true)
                if not p then ok = false; break end
                if label:sub(1, #w) == w then score = score + 4
                elseif label:find(w, 1, true) then score = score + 2 end
                if hay:find("%f[%w]" .. w:gsub("%p", "%%%0")) then score = score + 1 end
            end
            if ok then hits[#hits + 1] = { a = a, s = score } end
        end
        table.sort(hits, function(x, y) if x.s ~= y.s then return x.s > y.s end return x.a.label:lower() < y.a.label:lower() end)
        local items = { { text = "⟲  New search", callback = function() askSearch() end },
            { text = "◀  All categories", callback = function() home() end } }
        for _, h in ipairs(hits) do items[#items + 1] = item(h.a) end
        if #hits == 0 then items[#items + 1] = { text = "Nothing matches “" .. q .. "”. Try fewer or shorter words." } end
        K.refill(menu, string.format("“%s” · %d app%s", q, #hits, #hits == 1 and "" or "s"), items)
    end
    function askSearch()
        K.input("Find an app", "words from its name or what it does", search, st:readSetting("last"))
    end

    local function category(c)
        local items = { { text = "◀  All categories", callback = function() home() end } }
        for _, a in ipairs(apps) do if a.cat == c then items[#items + 1] = item(a) end end
        K.refill(menu, c .. " · " .. (#items - 1), items)
    end

    function home()
        local items = {
            { text = "⌕  Search apps…", callback = function() askSearch() end },
            { text = "⚄  Surprise me (a random app)", callback = function()
                if #apps > 0 then open(apps[math.random(#apps)]) end end },
        }
        local recent = st:readSetting("recent") or {}
        for i, n in ipairs(recent) do
            local a = byName(n)
            if a and i <= 4 then local it = item(a); it.text = "↺  " .. it.text; items[#items + 1] = it end
        end
        local counts, cats = {}, {}
        for _, a in ipairs(apps) do
            if not counts[a.cat] then counts[a.cat] = 0; cats[#cats + 1] = a.cat end
            counts[a.cat] = counts[a.cat] + 1
        end
        table.sort(cats)
        for _, c in ipairs(cats) do
            items[#items + 1] = { text = "▸  " .. c, mandatory = tostring(counts[c]), callback = function() category(c) end }
        end
        if menu then K.refill(menu, "Find an App · " .. #apps .. " apps", items)
        else
            menu = K.menu{ title = "Find an App · " .. #apps .. " apps", items = items, per_page = 8,
                on_close = function() menu = nil; on_close() end }
        end
    end

    -- open an app in this session; closing it brings the finder back
    function open(a)
        local fn = _G.KT_APPS[a.name]
        if not fn then return K.info("That app isn't installed on this Kobo.") end
        remember(a.name)
        local m = menu
        menu = nil
        if m then m.close_callback = nil; UIManager:close(m) end
        UIManager:nextTick(function()
            local ok, err = pcall(fn, function() home() end)
            if not ok then K.info("Couldn't open " .. a.label .. ": " .. tostring(err)); home() end
        end)
    end

    math.randomseed(os.time())
    home()
end

return WidgetContainer:extend{ name = "kt_findapp", is_doc_only = false }
