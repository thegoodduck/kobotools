-- kobotools: xkcd comic reader
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.xkcd = function(on_close)
    local KT = package.loaded["kt_common"]
    local H = dofile(plugin_dir .. "/knet.lua")
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")
    local ImageWidget = require("ui/widget/imagewidget")
    local json = require("json")
    local Device = require("device")
    local Screen = Device.screen

    local S = H.settings("xkcd")
    local data_dir = KT.dataDir("xkcd")
    local cache_dir = data_dir .. "/cache"
    if lfs.attributes(cache_dir, "mode") ~= "directory" then lfs.mkdir(cache_dir) end
    math.randomseed(os.time())

    local favs = S:readSetting("favs") or {}
    local latest = tonumber(S:readSetting("latest")) or 0
    local cur -- { num, title, alt, img, day, month, year, path }
    local app
    local img_widget

    local function save()
        S:saveSetting("favs", favs)
        S:saveSetting("latest", latest)
        S:saveSetting("last", cur and cur.num or nil)
        S:flush()
    end

    local function favIndex(n)
        for i, f in ipairs(favs) do if f.num == n then return i end end
    end

    -- ---------- cache ----------
    local function metaPath(n) return cache_dir .. "/" .. n .. ".json" end

    local function readMeta(n)
        local fh = io.open(metaPath(n), "r")
        if not fh then return nil end
        local body = fh:read("*a")
        fh:close()
        local ok, d = pcall(json.decode, body)
        if ok and type(d) == "table" and d.num then return d end
    end

    local function imgPath(meta)
        local ext = tostring(meta.img or ""):match("%.(%a+)$") or "png"
        return cache_dir .. "/" .. meta.num .. "." .. ext:lower()
    end

    local function fileSize(p) return lfs.attributes(p, "size") or 0 end

    local function cachedComic(n)
        local meta = readMeta(n)
        if not meta then return nil end
        local p = imgPath(meta)
        if fileSize(p) > 0 then
            meta.path = p
            return meta
        end
    end

    local function prune()
        pcall(function()
            local list = {}
            for f in lfs.dir(cache_dir) do
                if not f:find("^%.") then
                    local at = lfs.attributes(cache_dir .. "/" .. f)
                    if at then list[#list + 1] = { p = cache_dir .. "/" .. f, t = at.modification or 0 } end
                end
            end
            if #list > 80 then
                table.sort(list, function(a, b) return a.t > b.t end)
                for i = 81, #list do os.remove(list[i].p) end
            end
        end)
    end

    -- Blocking. n = nil -> latest. Returns comic table or nil, err.
    local function loadComic(n)
        if n then
            local c = cachedComic(n)
            if c then return c end
        end
        local meta = n and readMeta(n)
        if not meta then
            local url = n and ("https://xkcd.com/" .. n .. "/info.0.json") or "https://xkcd.com/info.0.json"
            local d, err = H.getJSON(url)
            if not d then
                if tostring(err):find("404") then return nil, "Comic #" .. tostring(n) .. " does not exist." end
                return nil, err
            end
            if not d.num or not d.img then return nil, "unexpected response" end
            meta = {
                num = tonumber(d.num), title = d.safe_title or d.title or "", alt = d.alt or "",
                img = d.img, day = d.day, month = d.month, year = d.year, transcript = d.transcript or "",
            }
            local fh = io.open(metaPath(meta.num), "w")
            if fh then fh:write(json.encode(meta)); fh:close() end
        end
        local p = imgPath(meta)
        if fileSize(p) == 0 then
            local ok, err = H.download(meta.img, p)
            if not ok then return nil, "image download failed: " .. tostring(err) end
        end
        meta.path = p
        if not n then latest = meta.num end
        prune()
        return meta
    end

    -- ---------- screen ----------
    local function freeImage()
        if img_widget then pcall(function() img_widget:free() end); img_widget = nil end
    end

    local function show(c)
        cur = c
        if c.num > latest then latest = c.num end
        save()
        freeImage()
        app:rebuild()
        UIManager:setDirty(app, "full")
    end

    local function goTo(n, silent)
        if n == 404 then n = 405 end
        if n < 1 then n = 1 end
        local c = cachedComic(n)
        if c then show(c); return end
        H.work("Loading xkcd #" .. n .. "...", function() return loadComic(n) end, function(comic, err)
            if not comic then H.info("Could not load comic:\n" .. tostring(err), 6); return end
            show(comic)
        end)
    end

    local function goLatest()
        H.work("Loading latest xkcd...", function() return loadComic(nil) end, function(comic, err)
            if not comic then H.info("Could not load comic:\n" .. tostring(err), 6); return end
            show(comic)
        end)
    end

    local function goRandom()
        if latest < 2 then goLatest(); return end
        local n = math.random(1, latest)
        if n == 404 then n = 403 end
        goTo(n)
    end

    local function prev()
        if not cur or cur.num <= 1 then return end
        local n = cur.num - 1
        if n == 404 then n = 403 end
        goTo(n)
    end

    local function nxt()
        if not cur then return end
        if latest > 0 and cur.num >= latest then
            H.info("This is the latest comic.", 2)
            return
        end
        local n = cur.num + 1
        if n == 404 then n = 405 end
        goTo(n)
    end

    local function showAlt()
        if not cur then return end
        local text = cur.title .. "\n" .. string.rep("-", 24) .. "\n\n" .. cur.alt
        if cur.transcript and cur.transcript ~= "" then
            text = text .. "\n\nTranscript:\n" .. cur.transcript
        end
        H.viewer("#" .. cur.num .. "  " .. cur.title, text, {
            font_size = 32, width = UI.sw - 60, height = math.floor(UI.sh * 0.55),
        })
    end

    local function toggleFav()
        if not cur then return end
        local i = favIndex(cur.num)
        if i then
            table.remove(favs, i)
            H.info("Removed from favourites.", 2)
        else
            favs[#favs + 1] = { num = cur.num, title = cur.title }
            table.sort(favs, function(a, b) return a.num < b.num end)
            H.info("Added to favourites.", 2)
        end
        save()
        app:rebuild()
    end

    local function showFavs()
        if #favs == 0 then
            H.info("No favourites yet.\nUse the Favourite button on a comic.", 4)
            return
        end
        local m
        local function items()
            local t = {}
            for _i, f in ipairs(favs) do
                t[#t + 1] = {
                    text = f.title, mandatory = "#" .. f.num,
                    callback = function() UIManager:close(m); goTo(f.num) end,
                    hold_callback = function()
                        H.confirm("Remove \"" .. f.title .. "\" from favourites?", function()
                            local i = favIndex(f.num)
                            if i then table.remove(favs, i) end
                            save()
                            if #favs == 0 then UIManager:close(m) else m:switchItemTable("Favourites (hold to remove)", items()) end
                            app:rebuild()
                        end, "Remove")
                    end,
                }
            end
            return t
        end
        m = H.menu{ title = "Favourites (hold to remove)", items = items(), per_page = 9, font_size = 30 }
    end

    local function zoom()
        if not cur or not cur.path then return end
        local ok, err = pcall(function()
            local ImageViewer = require("ui/widget/imageviewer")
            UIManager:show(ImageViewer:new{ file = cur.path, fullscreen = true, with_title_bar = false })
        end)
        if not ok then H.info("Zoom failed: " .. tostring(err)) end
    end

    local function gotoNumber()
        H.input("Go to comic number", "1 - " .. (latest > 0 and latest or "latest"), function(t)
            local n = tonumber(H.trim(t))
            if not n or n < 1 or n ~= math.floor(n) then H.info("Enter a comic number."); return end
            if latest > 0 and n > latest then n = latest end
            goTo(n)
        end, nil, true)
    end

    local function toggleChrome()
        app.immersive = not app.immersive
        app:rebuild()
        UIManager:setDirty(app, "full")
    end

    local function build(a, bw, bh)
        local m = 12
        if not cur then
            return UI.vcol({ UI.vspace(40), UI.para("No comic loaded yet.", 32, bw - 2 * m), UI.vspace(30),
                UI.btn{ text = "Load latest", w = 400, h = 100, size = 32, cb = goLatest } }, 0)
        end
        local imgw, imgh
        if a.immersive then
            imgw, imgh = bw, bh
        else
            local caption_h, row_h = 64, 88
            imgw, imgh = bw - 2 * m, bh - caption_h - 2 * row_h - 56
        end
        freeImage()
        local iok, iw = pcall(ImageWidget.new, ImageWidget, {
            file = cur.path, width = imgw, height = imgh, scale_factor = 0,
            file_do_cache = false, alpha = false,
        })
        local picture
        if iok then
            img_widget = iw
            picture = UI.btn{ widget = img_widget, w = imgw, h = imgh, border = 0, radius = 0, cb = toggleChrome }
        else
            picture = UI.btn{ widget = UI.para("Cannot display this image.\n(" .. tostring(iw) .. ")", 28, imgw - 40),
                w = imgw, h = imgh, border = 0, radius = 0, cb = toggleChrome }
        end
        if a.immersive then return picture end

        local fav = favIndex(cur.num) ~= nil
        local cap = "#" .. cur.num .. "  " .. cur.title .. (fav and "  [fav]" or "")
        local caption = UI.fixed(UI.hrow({ UI.hspace(m), UI.text(cap, 34, { bold = true, max_width = bw - 2 * m }) }, 0), bw, 64)
        local function row(defs)
            local gap = 8
            local w = math.floor((bw - 2 * m - gap * (#defs - 1)) / #defs)
            local cells = {}
            for _i, d in ipairs(defs) do
                cells[#cells + 1] = UI.btn{ text = d[1], w = w, h = 88, size = 24, cb = d[2], enabled = d[3] ~= false }
            end
            return UI.hrow(cells, gap)
        end
        local r1 = row{
            { "< Prev", prev, cur.num > 1 }, { "Next >", nxt, latest == 0 or cur.num < latest },
            { "Random", goRandom }, { "Latest", goLatest, cur.num ~= latest }, { "Go to #", gotoNumber },
        }
        local r2 = row{
            { "Alt text", showAlt }, { "Zoom", zoom },
            { fav and "Unfav" or "Add fav", toggleFav }, { "All favs", showFavs },
        }
        return UI.vcol({
            caption,
            UI.hrow({ UI.hspace(m), picture }, 0), UI.vspace(8), UI.hrow({ UI.hspace(m), r1 }, 0),
            UI.vspace(0), UI.hrow({ UI.hspace(m), r2 }, 0),
        }, 4)
    end

    app = UI.app{
        title = "xkcd",
        on_exit = on_close,
        build = build,
        before_exit = freeImage,
        on_swipe = function(dir)
            if dir == "west" then nxt() elseif dir == "east" then prev() end
        end,
    }

    -- initial comic: latest if online, else the last one viewed from the cache
    local function start()
        local last = tonumber(S:readSetting("last"))
        H.work("Loading latest xkcd...", function() return loadComic(nil) end, function(comic, err)
            if comic then show(comic); return end
            local c = last and cachedComic(last)
            if not c then
                -- any cached comic
                pcall(function()
                    for f in lfs.dir(cache_dir) do
                        local n = f:match("^(%d+)%.json$")
                        if n and not c then c = cachedComic(tonumber(n)) end
                    end
                end)
            end
            if c then
                show(c)
                H.info("Offline: showing a cached comic.\n" .. tostring(err), 4)
            else
                local ConfirmBox = require("ui/widget/confirmbox")
                UIManager:show(ConfirmBox:new{
                    text = "Could not load xkcd:\n" .. tostring(err),
                    ok_text = "Retry", cancel_text = "Exit",
                    ok_callback = start,
                    cancel_callback = function() app:exit() end,
                })
            end
        end)
    end
    start()
end

return WidgetContainer:extend{ name = "kt_xkcd", is_doc_only = false }
