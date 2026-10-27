-- kobotools: Wikipedia daily featured content (article, most read, in the news, picture of the day)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.featured = function(on_close)
    local KT = package.loaded["kt_common"]
    local H = dofile(plugin_dir .. "/knet.lua")
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")
    local json = require("json")

    local S = H.settings("featured")
    local cache_dir = KT.dataDir("featured") .. "/cache"
    if lfs.attributes(cache_dir, "mode") ~= "directory" then lfs.mkdir(cache_dir) end

    local TODAY_TTL = 3 * 3600
    local cur_date -- "YYYY-MM-DD"
    local day -- trimmed data for cur_date
    local main

    -- ---------- dates ----------
    local function today() return os.date("!%Y-%m-%d") end
    local function parse(d)
        local y, m, dd = tostring(d):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
        if not y then return nil end
        return tonumber(y), tonumber(m), tonumber(dd)
    end
    local function shift(d, delta)
        local y, m, dd = parse(d)
        return os.date("%Y-%m-%d", os.time{ year = y, month = m, day = dd, hour = 12 } + delta * 86400)
    end
    local function validDate(d)
        local y, m, dd = parse(d)
        if not y or y < 2000 then return false end
        if m < 1 or m > 12 or dd < 1 or dd > 31 then return false end
        return shift(d, 0) == d
    end
    local function prettyDate(d)
        local y, m, dd = parse(d)
        return os.date("%a %d %b %Y", os.time{ year = y, month = m, day = dd, hour = 12 })
    end

    -- ---------- data ----------
    local function clean(s)
        if type(s) ~= "string" then return "" end
        return H.trim(H.html2text(s))
    end
    local function titleOf(t)
        if type(t) ~= "table" then return "?" end
        local n = t.titles and t.titles.normalized
        return n or (tostring(t.title or "?"):gsub("_", " "))
    end
    local function summary(a)
        return {
            title = titleOf(a), desc = clean(a.description), extract = clean(a.extract),
            url = a.content_urls and a.content_urls.desktop and a.content_urls.desktop.page or nil,
            views = a.views,
        }
    end

    local function trim(raw)
        local t = {}
        if type(raw.tfa) == "table" then t.tfa = summary(raw.tfa) end
        t.mostread = {}
        local arts = raw.mostread and raw.mostread.articles or {}
        for i, a in ipairs(arts) do
            if i > 15 then break end
            t.mostread[#t.mostread + 1] = summary(a)
        end
        t.mostread_date = raw.mostread and raw.mostread.date or nil
        t.news = {}
        for _i, n in ipairs(raw.news or {}) do
            local links = {}
            for _j, l in ipairs(n.links or {}) do
                if #links < 4 then links[#links + 1] = titleOf(l) end
            end
            t.news[#t.news + 1] = { story = clean(n.story), links = links }
        end
        local im = raw.image
        if type(im) == "table" then
            local thumb = im.thumbnail and im.thumbnail.source
            t.image = {
                title = tostring(im.title or ""):gsub("^File:", ""):gsub("_", " "),
                thumb = thumb,
                caption = clean(im.description and im.description.text or ""),
                artist = im.artist and im.artist.text or nil,
                license = im.license and im.license.type or nil,
                page = im.file_page,
            }
        end
        return t
    end

    local function cacheFile(d) return cache_dir .. "/" .. d .. ".json" end
    local function readCache(d)
        local fh = io.open(cacheFile(d), "r")
        if not fh then return nil end
        local body = fh:read("*a")
        fh:close()
        local ok, t = pcall(json.decode, body)
        if ok and type(t) == "table" and t.fetched and t.day then return t end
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

    -- Blocking. Returns trimmed day table or nil, err.
    local function fetchDay(d)
        local y, m, dd = d:match("^(%d+)-(%d+)-(%d+)$")
        local path = string.format("%s/%s/%s", y, m, dd)
        local urls = {
            "https://api.wikimedia.org/feed/v1/wikipedia/en/featured/" .. path,
            "https://en.wikipedia.org/api/rest_v1/feed/featured/" .. path,
        }
        local raw, err
        for _i, u in ipairs(urls) do
            raw, err = H.getJSON(u, 15, 60)
            if raw and (raw.tfa or raw.mostread or raw.image) then break end
            raw = nil
        end
        if not raw then return nil, err or "unexpected response" end
        local t = trim(raw)
        local fh = io.open(cacheFile(d), "w")
        if fh then fh:write(json.encode({ fetched = os.time(), day = t })); fh:close() end
        prune()
        return t
    end

    -- ---------- picture ----------
    local function picPath(d, url)
        local ext = tostring(url or ""):gsub("[?#].*$", ""):match("%.(%a+)$") or "jpg"
        ext = ext:lower()
        if #ext > 4 then ext = "jpg" end
        return cache_dir .. "/pod_" .. d .. "." .. ext
    end
    local function ensurePicture(d, im)
        if not im or not im.thumb then return nil, "no picture for this day" end
        local p = picPath(d, im.thumb)
        if (lfs.attributes(p, "size") or 0) > 0 then return p end
        local ok, err = H.download(im.thumb, p)
        if not ok then return nil, err end
        return p
    end

    -- Load an image file as an 8-bit greyscale blitbuffer.
    local function loadGray(path)
        local Blitbuffer = require("ffi/blitbuffer")
        local RenderImage = require("ui/renderimage")
        local bb = RenderImage:renderImageFile(path, false)
        if not bb then return nil end
        local g = Blitbuffer.new(bb:getWidth(), bb:getHeight(), Blitbuffer.TYPE_BB8)
        g:fill(Blitbuffer.COLOR_WHITE)
        g:blitFrom(bb, 0, 0, 0, 0, bb:getWidth(), bb:getHeight())
        bb:free()
        return g
    end

    local pic_app, pic_widget
    local function showPicture()
        local im = day and day.image
        if not im then H.info("No picture of the day in this feed."); return end
        local d = cur_date
        H.work("Downloading picture...", function() return ensurePicture(d, im) end, function(p, err)
            if not p then H.info("Could not get the picture:\n" .. tostring(err), 6); return end
            local gray = loadGray(p)
            if not gray then H.info("Could not decode the picture."); return end
            local ImageWidget = require("ui/widget/imagewidget")
            local function closePic()
                if pic_widget then pcall(function() pic_widget:free() end); pic_widget = nil end
                if pic_app then UIManager:close(pic_app); pic_app = nil end
                UIManager:setDirty(main or "all", "full")
            end
            pic_app = UI.app{
                title = "Picture of the day",
                on_exit = closePic,
                build = function(a, bw, bh)
                    local mg = 24
                    local rows = {}
                    rows[#rows + 1] = UI.hrow({ UI.hspace(mg), UI.text(prettyDate(d), 28, { bold = true }) }, 0)
                    rows[#rows + 1] = UI.vspace(8)
                    local imgw, imgh = bw - 2 * mg, 600
                    if pic_widget then pcall(function() pic_widget:free() end) end
                    pic_widget = ImageWidget:new{
                        image = gray, image_disposable = false, width = imgw, height = imgh,
                        scale_factor = 0, alpha = false,
                    }
                    rows[#rows + 1] = UI.hrow({ UI.hspace(mg), UI.fixed(pic_widget, imgw, imgh) }, 0)
                    rows[#rows + 1] = UI.vspace(10)
                    local cap = im.caption ~= "" and im.caption or im.title
                    local extra = {}
                    if im.artist and im.artist ~= "" then extra[#extra + 1] = "Photo: " .. im.artist end
                    if im.license then extra[#extra + 1] = im.license end
                    if #cap > 700 then cap = cap:sub(1, 700):gsub("[\128-\191]*$", "") .. "..." end
                    rows[#rows + 1] = UI.hrow({ UI.hspace(mg), UI.para(cap, 26, bw - 2 * mg, { height = 300 }) }, 0)
                    if #extra > 0 then
                        rows[#rows + 1] = UI.vspace(6)
                        rows[#rows + 1] = UI.hrow({ UI.hspace(mg), UI.para(table.concat(extra, "  -  "), 20, bw - 2 * mg) }, 0)
                    end
                    rows[#rows + 1] = UI.vspace(12)
                    rows[#rows + 1] = UI.hrow({ UI.hspace(mg),
                        UI.btn{ text = "Back", w = bw - 2 * mg, h = 90, size = 30, cb = closePic } }, 0)
                    return UI.vcol(rows, 0)
                end,
            }
            UIManager:setDirty(pic_app, "full")
        end)
    end

    -- ---------- text screens ----------
    local function fmtViews(n)
        local s = tostring(math.floor(tonumber(n) or 0))
        local r = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
        return (r:gsub("^,", ""))
    end

    local function showArticle(a, heading)
        if not a then H.info("Nothing to show."); return end
        local L = { a.title, string.rep("=", 30) }
        if a.desc and a.desc ~= "" then L[#L + 1] = a.desc end
        if a.views then L[#L + 1] = fmtViews(a.views) .. " views" end
        L[#L + 1] = ""
        L[#L + 1] = (a.extract and a.extract ~= "") and a.extract or "(no summary available)"
        if a.url then L[#L + 1] = ""; L[#L + 1] = a.url end
        H.viewer(heading or "Wikipedia", table.concat(L, "\n"), { font_size = 28 })
    end

    local function showMostRead()
        local list = day and day.mostread or {}
        if #list == 0 then H.info("No most-read list in this day's feed."); return end
        local items = {}
        for i, a in ipairs(list) do
            items[#items + 1] = { text = string.format("%2d. %s", i, a.title), mandatory = fmtViews(a.views),
                callback = function() showArticle(a, "Most read") end }
        end
        H.menu{ title = "Most read" .. (day.mostread_date and (" (" .. day.mostread_date:gsub("Z$", "") .. ")") or ""),
            items = items, per_page = 8, font_size = 26 }
    end

    local function showNews()
        local list = day and day.news or {}
        if #list == 0 then
            H.info("This day's feed has no \"In the news\" section (Wikipedia usually only provides it for recent days).", 6)
            return
        end
        local L = { "In the news - " .. prettyDate(cur_date), string.rep("=", 30), "" }
        for _i, n in ipairs(list) do
            L[#L + 1] = "* " .. n.story
            if #n.links > 0 then L[#L + 1] = "   See: " .. table.concat(n.links, "; ") end
            L[#L + 1] = ""
        end
        H.viewer("In the news", table.concat(L, "\n"), { font_size = 28 })
    end

    -- ---------- main menu ----------
    local buildMain
    local function present(d, t)
        cur_date, day = d, t
        S:saveSetting("last_date", d)
        S:flush()
        if main then H.refill(main, "Featured " .. prettyDate(d), buildMain()) end
    end

    local function goDate(d, force)
        if d > today() then d = today() end
        local c = readCache(d)
        local fresh = c and (d < today() or os.time() - c.fetched < TODAY_TTL)
        if c and fresh and not force then return present(d, c.day) end
        H.work("Loading " .. d .. "...", function() return fetchDay(d) end, function(t, err)
            if not t then
                if c then
                    present(d, c.day)
                    H.info("Offline - showing cached data.\n" .. tostring(err), 5)
                elseif d == today() and not force then
                    -- today's feed can be missing just after UTC midnight: try yesterday
                    goDate(shift(d, -1))
                else
                    H.info("Could not load featured content:\n" .. tostring(err), 7)
                end
                return
            end
            present(d, t)
        end)
    end

    buildMain = function()
        local items = {}
        if not day then
            items[#items + 1] = { text = "Loading failed - tap to retry", bold = true, callback = function() goDate(cur_date or today(), true) end }
            items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
            return items
        end
        items[#items + 1] = { text = "Featured article: " .. (day.tfa and day.tfa.title or "(none)"), bold = true,
            callback = function() showArticle(day.tfa, "Featured article") end }
        items[#items + 1] = { text = "Most read", mandatory = tostring(#day.mostread), callback = showMostRead }
        items[#items + 1] = { text = "In the news", mandatory = tostring(#day.news), callback = showNews }
        items[#items + 1] = { text = "Picture of the day" .. (day.image and (": " .. day.image.title) or ""), callback = showPicture }
        items[#items + 1] = { text = "< Previous day", mandatory = shift(cur_date, -1), callback = function() goDate(shift(cur_date, -1)) end }
        items[#items + 1] = { text = "Next day >", mandatory = cur_date < today() and shift(cur_date, 1) or "latest",
            callback = function()
                if cur_date >= today() then H.info("This is the latest day.", 2); return end
                goDate(shift(cur_date, 1))
            end }
        items[#items + 1] = { text = "Go to date...", callback = function()
            H.input("Go to date", "YYYY-MM-DD", function(t)
                t = H.trim(t)
                if not validDate(t) then H.info("Enter a valid date as YYYY-MM-DD."); return end
                goDate(t)
            end, cur_date)
        end }
        items[#items + 1] = { text = "Refresh", callback = function() goDate(cur_date, true) end }
        items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
        return items
    end

    cur_date = os.getenv("KT_FEAT_DATE") or today() -- env: testing aid
    main = H.menu{ title = "Wikipedia Featured", items = buildMain(), on_close = on_close, per_page = 10, font_size = 26 }
    goDate(cur_date)

    -- testing aids (env): KT_FEAT_VIEW = article|mostread|news|picture, KT_FEAT_DATE = YYYY-MM-DD
    local tv = os.getenv("KT_FEAT_VIEW")
    if tv and tv ~= "" then
        UIManager:nextTick(function()
            if tv == "article" then showArticle(day and day.tfa, "Featured article")
            elseif tv == "mostread" then showMostRead()
            elseif tv == "news" then showNews()
            elseif tv == "picture" then showPicture() end
        end)
    end
end

return WidgetContainer:extend{ name = "kt_featured", is_doc_only = false }
