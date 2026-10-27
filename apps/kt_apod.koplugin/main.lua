-- kobotools: NASA Astronomy Picture of the Day
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.apod = function(on_close)
    local KT = package.loaded["kt_common"]
    local H = dofile(plugin_dir .. "/knet.lua")
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")
    local ImageWidget = require("ui/widget/imagewidget")
    local json = require("json")

    local S = H.settings("apod")
    local data_dir = KT.dataDir("apod")
    local cache_dir = data_dir .. "/cache"
    if lfs.attributes(cache_dir, "mode") ~= "directory" then lfs.mkdir(cache_dir) end
    math.randomseed(os.time())

    local FIRST = "1995-06-16"
    local api_key = S:readSetting("api_key") or "DEMO_KEY"
    local cur -- { date, title, explanation, url, media_type, copyright, path }
    local latest = nil -- newest date known to exist
    local app
    local img_widget

    local function save()
        S:saveSetting("api_key", api_key)
        S:saveSetting("last", cur and cur.date or nil)
        S:flush()
    end

    -- ---------- dates ----------
    local function today() return os.date("!%Y-%m-%d") end
    local function parse(d)
        local y, m, dd = tostring(d):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
        if not y then return nil end
        return tonumber(y), tonumber(m), tonumber(dd)
    end
    local function shift(d, delta)
        local y, m, dd = parse(d)
        local t = os.time{ year = y, month = m, day = dd, hour = 12 }
        return os.date("%Y-%m-%d", t + delta * 86400)
    end
    local function validDate(d)
        local y, m, dd = parse(d)
        if not y then return false end
        if m < 1 or m > 12 or dd < 1 or dd > 31 then return false end
        return shift(d, 0) == d
    end
    local function maxDate() return latest or today() end

    -- ---------- cache ----------
    local function metaPath(d) return cache_dir .. "/" .. d .. ".json" end
    local function readMeta(d)
        local fh = io.open(metaPath(d), "r")
        if not fh then return nil end
        local body = fh:read("*a")
        fh:close()
        local ok, t = pcall(json.decode, body)
        if ok and type(t) == "table" and t.date then return t end
    end
    local function imgPath(meta)
        local ext = tostring(meta.url or ""):match("%.(%a+)[%?#]?[^/]*$") or "jpg"
        ext = ext:lower()
        if #ext > 4 then ext = "jpg" end
        return cache_dir .. "/" .. meta.date .. "." .. ext
    end
    local function fileSize(p) return lfs.attributes(p, "size") or 0 end

    local function cachedApod(d)
        local meta = readMeta(d)
        if not meta then return nil end
        if meta.media_type ~= "image" then return meta end
        local p = imgPath(meta)
        if fileSize(p) > 0 then meta.path = p; return meta end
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
            if #list > 60 then
                table.sort(list, function(a, b) return a.t > b.t end)
                for i = 61, #list do os.remove(list[i].p) end
            end
        end)
    end

    local function apiUrl(d)
        local u = (os.getenv("KT_APOD_API") or "https://api.nasa.gov/planetary/apod") .. "?api_key=" .. H.urlencode(api_key)
        if d then u = u .. "&date=" .. d end
        return u
    end

    local function nasaError(err)
        err = tostring(err)
        if err:find("429") then
            return "NASA API rate limit reached (the shared DEMO_KEY allows only ~30 requests/hour).\n" ..
                "Wait a while, or set your own free key with the \"API key\" button."
        elseif err:find("403") then
            return "NASA rejected the API key (HTTP 403). Check it with the \"API key\" button."
        end
        return err
    end

    -- Blocking. d = nil -> today (falls back to yesterday if not published yet). Returns apod table or nil, err.
    local function loadApod(d)
        if d then
            local c = cachedApod(d)
            if c and (c.media_type ~= "image" or c.path) then return c end
        end
        local meta = d and readMeta(d)
        if not meta then
            local data, err = H.getJSON(apiUrl(d), 15, 60)
            if not data and not d and tostring(err):find("HTTP [45]") and not tostring(err):find("429") then
                -- today's picture is not out yet (NASA publishes on US Eastern time)
                d = shift(today(), -1)
                local c = cachedApod(d)
                if c then return c end
                data, err = H.getJSON(apiUrl(d), 15, 60)
            end
            if not data then return nil, nasaError(err) end
            if data.code or data.error then
                return nil, tostring((data.error and data.error.message) or data.msg or "NASA API error")
            end
            if not data.date or not data.title then return nil, "unexpected response" end
            meta = {
                date = data.date, title = data.title, explanation = data.explanation or "",
                url = data.url or "", media_type = data.media_type or "image", copyright = data.copyright,
            }
            local fh = io.open(metaPath(meta.date), "w")
            if fh then fh:write(json.encode(meta)); fh:close() end
        end
        if meta.media_type == "image" and meta.url ~= "" then
            local p = imgPath(meta)
            if fileSize(p) == 0 then
                local ok, err = H.download(meta.url, p)
                if not ok then return nil, "image download failed: " .. tostring(err) end
            end
            meta.path = p
        end
        if not d or meta.date > (latest or "") then
            if meta.date <= today() then latest = meta.date end
        end
        prune()
        return meta
    end

    -- ---------- screen ----------
    local function freeImage()
        if img_widget then pcall(function() img_widget:free() end); img_widget = nil end
    end

    local function show(c)
        cur = c
        if not latest or c.date > latest then
            if c.date <= today() then latest = c.date end
        end
        save()
        freeImage()
        app:rebuild()
        UIManager:setDirty(app, "full")
    end

    local function goDate(d)
        if d < FIRST then d = FIRST end
        if d > maxDate() then d = maxDate() end
        local c = cachedApod(d)
        if c then show(c); return end
        H.work("Loading APOD " .. d .. "...", function() return loadApod(d) end, function(a, err)
            if not a then H.info("Could not load APOD:\n" .. tostring(err), 7); return end
            show(a)
        end)
    end

    local function goToday()
        H.work("Loading today's APOD...", function() return loadApod(nil) end, function(a, err)
            if not a then H.info("Could not load APOD:\n" .. tostring(err), 7); return end
            show(a)
        end)
    end

    local function prev()
        if not cur or cur.date <= FIRST then return end
        goDate(shift(cur.date, -1))
    end

    local function nxt()
        if not cur then return end
        if cur.date >= maxDate() then H.info("This is the latest picture.", 2); return end
        goDate(shift(cur.date, 1))
    end

    local function goRandom()
        local last = maxDate()
        local y1, m1, d1 = parse(FIRST)
        local y2, m2, d2 = parse(last)
        local t1 = os.time{ year = y1, month = m1, day = d1, hour = 12 }
        local t2 = os.time{ year = y2, month = m2, day = d2, hour = 12 }
        local days = math.floor((t2 - t1) / 86400)
        goDate(shift(FIRST, math.random(0, days)))
    end

    local function askDate()
        H.input("Go to date", "YYYY-MM-DD (" .. FIRST .. " to " .. maxDate() .. ")", function(t)
            t = H.trim(t)
            if not validDate(t) then H.info("Enter a valid date as YYYY-MM-DD."); return end
            if t < FIRST or t > maxDate() then
                H.info("The date must be between " .. FIRST .. " and " .. maxDate() .. ".", 5)
                return
            end
            goDate(t)
        end, cur and cur.date or nil)
    end

    local function askKey()
        H.input("NASA API key", "get a free key at api.nasa.gov (blank = DEMO_KEY)", function(t)
            t = H.trim(t)
            if t == "" then t = "DEMO_KEY" end
            if not t:match("^[%w_%-]+$") then H.info("Invalid key."); return end
            api_key = t
            save()
            H.info("API key saved" .. ((t == "DEMO_KEY") and " (DEMO_KEY)." or "."), 3)
        end, (api_key ~= "DEMO_KEY") and api_key or nil)
    end

    local function explain()
        if not cur then return end
        local text = cur.title .. "\n" .. string.rep("=", 30) .. "\n" .. cur.date ..
            (cur.copyright and ("   (c) " .. tostring(cur.copyright):gsub("\n", " ")) or "") .. "\n\n" ..
            (cur.explanation or "")
        if cur.media_type ~= "image" and cur.url and cur.url ~= "" then
            text = text .. "\n\nVideo / media link:\n" .. cur.url
        end
        H.viewer("APOD " .. cur.date, text, { font_size = 28 })
    end

    local function zoom()
        if not cur or not cur.path then H.info("No image to zoom."); return end
        local ok, err = pcall(function()
            local ImageViewer = require("ui/widget/imageviewer")
            UIManager:show(ImageViewer:new{ file = cur.path, fullscreen = true, with_title_bar = false })
        end)
        if not ok then H.info("Zoom failed: " .. tostring(err)) end
    end

    local function toggleChrome()
        app.immersive = not app.immersive
        app:rebuild()
        UIManager:setDirty(app, "full")
    end

    local function build(a, bw, bh)
        local m = 12
        if not cur then
            return UI.vcol({ UI.vspace(40), UI.hrow({ UI.hspace(m), UI.para("No picture loaded yet.", 32, bw - 2 * m) }, 0),
                UI.vspace(30),
                UI.hrow({ UI.hspace(m), UI.btn{ text = "Load today's", w = 400, h = 100, size = 28, cb = goToday } }, 0) }, 0)
        end
        local imgw, imgh
        if a.immersive then
            imgw, imgh = bw, bh
        else
            imgw, imgh = bw - 2 * m, bh - 64 - 2 * 88 - 56
        end
        freeImage()
        local picture
        if cur.media_type == "image" and cur.path then
            local iok, iw = pcall(ImageWidget.new, ImageWidget, {
                file = cur.path, width = imgw, height = imgh, scale_factor = 0,
                file_do_cache = false, alpha = false,
            })
            if iok then
                img_widget = iw
                picture = UI.btn{ widget = img_widget, w = imgw, h = imgh, border = 0, radius = 0, cb = toggleChrome }
            else
                picture = UI.btn{ widget = UI.para("Cannot display this image.\n(" .. tostring(iw) .. ")", 28, imgw - 40),
                    w = imgw, h = imgh, border = 0, radius = 0, cb = toggleChrome }
            end
        else
            local snippet = cur.explanation or ""
            if #snippet > 600 then snippet = snippet:sub(1, 600):gsub("[\128-\191]*$", "") .. "..." end
            local txt = "Today's entry is not a still image (" .. tostring(cur.media_type) .. ").\n\n" ..
                cur.title .. "\n\nOpen this link in a browser:\n" .. tostring(cur.url) ..
                "\n\n" .. snippet .. "\n\n(Tap Explanation for the full text.)"
            picture = UI.btn{ widget = UI.para(txt, 28, imgw - 60, { height = imgh - 40 }), w = imgw, h = imgh, border = 2, radius = 6,
                cb = toggleChrome, align = "left" }
        end
        if a.immersive then return picture end

        local cap = cur.date .. "  " .. cur.title
        local caption = UI.fixed(UI.hrow({ UI.hspace(m), UI.text(cap, 32, { bold = true, max_width = bw - 2 * m }) }, 0), bw, 64)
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
            { "< Prev", prev, cur.date > FIRST }, { "Next >", nxt, cur.date < maxDate() },
            { "Random", goRandom }, { "Today", goToday, cur.date ~= latest }, { "Date...", askDate },
        }
        local r2 = row{ { "Explanation", explain }, { "Zoom", zoom, cur.path ~= nil }, { "API key", askKey } }
        return UI.vcol({
            caption,
            UI.hrow({ UI.hspace(m), picture }, 0), UI.vspace(8), UI.hrow({ UI.hspace(m), r1 }, 0),
            UI.vspace(0), UI.hrow({ UI.hspace(m), r2 }, 0),
        }, 4)
    end

    app = UI.app{
        title = "NASA APOD",
        on_exit = on_close,
        build = build,
        before_exit = freeImage,
        on_swipe = function(dir)
            if dir == "west" then nxt() elseif dir == "east" then prev() end
        end,
    }

    local function start()
        local last = S:readSetting("last")
        H.work("Loading today's APOD...", function() return loadApod(nil) end, function(a, err)
            if a then show(a); return end
            local c = last and cachedApod(last)
            if not c then
                pcall(function()
                    for f in lfs.dir(cache_dir) do
                        local d = f:match("^(%d%d%d%d%-%d%d%-%d%d)%.json$")
                        if d and not c then c = cachedApod(d) end
                    end
                end)
            end
            if c then
                show(c)
                H.info("Showing a cached picture.\n" .. tostring(err), 6)
            else
                local ConfirmBox = require("ui/widget/confirmbox")
                UIManager:show(ConfirmBox:new{
                    text = "Could not load APOD:\n" .. tostring(err),
                    ok_text = "Retry", cancel_text = "Exit",
                    ok_callback = start,
                    cancel_callback = function() app:exit() end,
                })
            end
        end)
    end
    start()
end

return WidgetContainer:extend{ name = "kt_apod", is_doc_only = false }
