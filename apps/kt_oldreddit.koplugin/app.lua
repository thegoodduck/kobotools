-- kobotools: Old Reddit. A native e-ink client for old.reddit.com, signed in with your own session
-- (cookie imported from the PC, or old.reddit's username/password login). Pages are plain HTML parsed
-- by ktor_html.lua; no JavaScript, no browser.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

return function(on_close)
    if not package.path:find(plugin_dir, 1, true) then
        package.path = plugin_dir .. "/?.lua;" .. package.path
    end
    local KT = package.loaded["kt_common"]
    local K = require("ktkit")
    local P = require("ktor_html")
    local N = require("ktor_net")
    local UIManager = require("ui/uimanager")
    local Screen = require("device").screen
    local Font = require("ui/font")
    local Geom = require("ui/geometry")
    local Blitbuffer = require("ffi/blitbuffer")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local TitleBar = require("ui/widget/titlebar")
    local ButtonTable = require("ui/widget/buttontable")
    local ButtonDialog = require("ui/widget/buttondialog")
    local ScrollTextWidget = require("ui/widget/scrolltextwidget")
    local InputDialog = require("ui/widget/inputdialog")
    local InfoMessage = require("ui/widget/infomessage")
    local LuaSettings = require("luasettings")

    local dir = KT.dataDir("oldreddit")
    local st = LuaSettings:open(dir .. "/settings.lua")
    N.init(st, dir)
    local imported = N.importCookieFile()
    local W, H = Screen:getWidth(), Screen:getHeight()
    local font_size = st:readSetting("font_size") or 19
    local feed = st:readSetting("feed") or { sub = nil, sort = "hot" }
    local subs = st:readSetting("subs") or {}
    if not st:readSetting("foryou_intro") then feed.foryou = true; st:saveSetting("foryou_intro", true) end
    -- For You: what it learned lives in foryou.lua, posts waiting to be shown in pool.json
    local FYM = require("ktor_feed")
    local fyst = LuaSettings:open(dir .. "/foryou.lua")
    math.randomseed(os.time())
    local FY = FYM.new(fyst:readSetting("state") or {})

    -- ------------------------------------------------------------ helpers
    local function ago(t)
        if not t then return "" end
        local d = os.time() - t
        if d < 3600 then return math.max(1, math.floor(d / 60)) .. "m"
        elseif d < 86400 then return math.floor(d / 3600) .. "h"
        elseif d < 86400 * 365 then return math.floor(d / 86400) .. "d" end
        return math.floor(d / (86400 * 365)) .. "y"
    end
    local function num(n)
        if not n then return "•" end
        if n >= 10000 then return string.format("%.0fk", n / 1000)
        elseif n >= 1000 then return string.format("%.1fk", n / 1000) end
        return tostring(n)
    end
    local function info(t, secs) UIManager:show(InfoMessage:new{ text = tostring(t), timeout = secs }) end
    -- run fn when online with a busy note; fn returns result or nil, err
    local function load(text, fn, done)
        K.work(text, function() return fn() end, function(res, err)
            if res == nil then info(err or "Failed", 6) else done(res) end
        end)
    end
    local function ask(title, prefill, cb, multiline)
        local dlg
        dlg = InputDialog:new{
            title = title, input = prefill or "", allow_newline = multiline or false,
            fullscreen = multiline or nil, condensed = multiline or nil,
            buttons = {{
                { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                { text = "OK", is_enter_default = not multiline, callback = function()
                    local s = dlg:getInputText(); UIManager:close(dlg); cb(s)
                end },
            }},
        }
        UIManager:show(dlg); dlg:onShowKeyboard()
    end

    -- ------------------------------------------------------------ media
    -- Images are decoded in memory and scaled to fit (never handed to ImageWidget as a file: it
    -- picks the decoder from the file extension and errors at paint time without one).
    local RenderImage = require("ui/renderimage")
    local ImageViewer = require("ui/widget/imageviewer")
    local function fitBB(bb, maxw, maxh, upscale)
        local w, h = bb:getWidth(), bb:getHeight()
        local sc = math.min(maxw / w, maxh / h)
        if sc >= 1 and not upscale then return bb end
        local nw, nh = math.max(1, math.floor(w * sc)), math.max(1, math.floor(h * sc))
        if nw == w and nh == h then return bb end
        return RenderImage:scaleBlitBuffer(bb, nw, nh, true)
    end
    local function decode(bytes, maxw, maxh, upscale)
        if not bytes or #bytes == 0 then return nil, "empty picture" end
        local ok, bb = pcall(RenderImage.renderImageData, RenderImage, bytes, #bytes, false)
        if not ok or not bb then return nil, "can't decode this picture" end
        local ok2, fit = pcall(fitBB, bb, maxw, maxh, upscale)
        if not ok2 or not fit then return nil, "can't scale this picture" end
        return fit
    end
    local bytes_cache, cache_size = {}, 0
    local function fetchBytes(url)
        if bytes_cache[url] then return bytes_cache[url] end
        local b, err = N.image(url)
        if not b then return nil, err end
        if cache_size + #b > 12 * 1024 * 1024 then bytes_cache, cache_size = {}, 0 end
        bytes_cache[url], cache_size = b, cache_size + #b
        return b
    end
    local function blank(text)
        local bb = Blitbuffer.new(W, math.floor(H / 3), Blitbuffer.TYPE_BBRGB32)
        bb:fill(Blitbuffer.COLOR_WHITE)
        pcall(K.drawText, bb, text, 36, 0, 0, W, math.floor(H / 3), K.DARK, true)
        return bb
    end
    -- picture URL for a link, or nil (GIPHY pages -> their small still frame)
    local function pictureURL(u)
        u = u or ""
        local gid = u:match("^https?://giphy%.com/gifs/[^?#]-([%w]+)$") or u:match("^https?://giphy%.com/gifs/([%w]+)")
        if gid then return "https://media.giphy.com/media/" .. gid .. "/giphy_s.gif" end
        local l = u:lower()
        local path = l:match("^[^?#]+") or ""
        if (l:find("^https?://[%w%-]*%.?redd%.it/") and not l:find("v%.redd%.it")) or l:find("^https?://i%.imgur%.com/")
            or l:find("giphy%.com/media/") or path:find("%.jpe?g$") or path:find("%.png$") or path:find("%.gif$") or path:find("%.webp$") then
            return u
        end
    end
    local function isPicture(u) return pictureURL(u) ~= nil end
    -- full-screen picture viewer; a gallery is one viewer: tap the right/left side for next/previous
    local function showMedia(urls, title)
        if not urls or #urls == 0 then return info("No pictures in this post.", 2) end
        load(#urls > 1 and ("Loading gallery (" .. #urls .. ")…") or "Loading picture…", function()
            local b, err = fetchBytes(urls[1])
            if not b then return nil, "Picture: " .. tostring(err) end
            return decode(b, W, H)
        end, function(first)
            local image = first
            if #urls > 1 then
                image = { first }
                for i = 2, #urls do
                    image[i] = function()
                        local b, err = fetchBytes(urls[i])
                        local bb = b and decode(b, W, H)
                        return bb or blank("Picture " .. i .. " failed: " .. tostring(err or "can't decode"))
                    end
                end
                image.image_disposable = true
            end
            UIManager:show(ImageViewer:new{
                image = image, image_disposable = true, fullscreen = true, with_title_bar = true,
                title_text = (title or "Picture") .. (#urls > 1 and ("  ·  " .. #urls .. " pictures · tap right side for next") or ""),
            })
        end)
    end
    -- ------------------------------------------------------------ video (frames from the PC)
    -- The Kobo can't decode Reddit's video; the PC bridge (tools/cc-bridge.py, same address/token
    -- as the Claude Code app) turns it into JPEG frames with ffmpeg. No sound.
    local function bridgeCfg()
        local cc = LuaSettings:open(KT.dataDir("ccremote") .. "/settings.lua"):readSetting("bridge")
        if cc and (cc.host or "") ~= "" and (cc.token or "") ~= "" then return cc end
    end
    local function bridgePost(cc, path, body)
        local http, ltn12, socketutil = require("socket.http"), require("ltn12"), require("socketutil")
        local json = require("rapidjson")
        local data = json.encode(body)
        local sink = {}
        socketutil:set_timeout(5, 20)
        local ok, r, code = pcall(http.request, { url = string.format("http://%s:%d%s", cc.host, tonumber(cc.port) or 8765, path),
            method = "POST", source = ltn12.source.string(data), sink = ltn12.sink.table(sink),
            headers = { Authorization = "Bearer " .. cc.token, ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#data) } })
        socketutil:reset_timeout()
        if not ok or r == nil then return nil, "can't reach the PC (is cc-bridge running?)" end
        local okj, res = pcall(json.decode, table.concat(sink))
        if code ~= 200 then return nil, (okj and type(res) == "table" and res.error) or ("PC answered HTTP " .. tostring(code)) end
        return okj and res or nil, "bad answer from the PC"
    end
    -- ------------------------------------------------------------ video (native: the Kobo plays it)
    -- kt_video's ktvdec downloads Reddit's HLS stream and decodes it here; the PC bridge below is the
    -- fallback when the engine is missing or the stream won't open. No sound (no speaker on the Kobo).
    local logger = require("logger")
    local function nativeV()
        local ok, V = pcall(require, "ktvideo")
        return ok and V and V.available() and V or nil
    end
    local bridgeVideo
    local function playVideo(url, title)
        local V = nativeV()
        if not V then return bridgeVideo(url, title) end
        local v = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = H } }
        v.key_events = { Close = { { "Back" } } }
        local alive, colour, shown, status = true, true, false, "Loading video…"
        local tb = TitleBar:new{ width = W, fullscreen = true, title = (title or "Video"):sub(1, 60), subtitle = "no sound · played on the Kobo",
            close_callback = function() v:close() end }
        local buttons, area_h, board, h, frame, tick, st
        local function setPP() pcall(K.setBtn, buttons:getButtonById("pp"), (st and st.state == "paused") and "▶ Play" or "‖ Pause") end
        local function toggle()
            if not h then return end
            st = h:status()
            if st.state == "ended" then h:seek(0); h:resume()
            elseif st.state == "paused" then h:resume() else h:pause() end
            UIManager:scheduleIn(0.3, function() if alive and h then st = h:status(); setPP(); UIManager:setDirty(v, "ui") end end)
        end
        local function skip(d) if h then st = h:status(); h:seek(math.max(0, (st.pos or 0) + d)) end end
        buttons = ButtonTable:new{ width = W - Screen:scaleBySize(8), sep_width = 0, buttons = {{
            { text = "‖ Pause", id = "pp", callback = toggle },
            { text = "« 10", callback = function() skip(-10) end },
            { text = "10 »", callback = function() skip(10) end },
            { text = "Colour ✓", id = "col", callback = function()
                colour = not colour
                pcall(K.setBtn, buttons:getButtonById("col"), colour and "Colour ✓" or "Fast (B/W)")
                UIManager:setDirty(v, "full")
            end },
            { text = "✕ Close", callback = function() v:close() end },
        }} }
        area_h = H - tb:getHeight() - buttons:getSize().h
        local fw, fh = W, area_h - area_h % 2
        frame = Blitbuffer.new(fw, fh, Blitbuffer.TYPE_BBRGB32)
        frame:fill(Blitbuffer.COLOR_BLACK)
        board = K.board(W, area_h, function(_, bb, x, y)
            K.fill(bb, x, y, W, area_h, K.BLACK)
            if shown then bb:blitFrom(frame, x, y, 0, 0, fw, fh) end
            if status ~= "" then K.drawText(bb, status, 34, x, y + area_h - 90, W, 80, K.WHITE, true) end
        end, function() toggle() end)
        v[1] = FrameContainer:new{ width = W, height = H, padding = 0, margin = 0, bordersize = 0,
            background = Blitbuffer.COLOR_BLACK, VerticalGroup:new{ align = "center", tb, board, buttons } }
        function v:close()
            if not alive then return end
            alive = false
            if h then h:stop(); h = nil end
            if frame then frame:free(); frame = nil end
            UIManager:close(self, "full")
        end
        function v:onClose() self:close() return true end
        local bgr = Screen.isBGRFrameBuffer and Screen:isBGRFrameBuffer()
        local err
        h, err = V.start{ url = url, w = fw, h = fh, fmt = bgr and "bgrx" or "rgbx", maxh = 480, timeout = 20 }
        if not h then
            alive = false; frame:free(); frame = nil
            logger.warn("kt_oldreddit native video:", err)
            return bridgeVideo(url, title)
        end
        tick = function()
            if not alive then return end
            st = h:status()
            if st.state == "error" then
                logger.warn("kt_oldreddit native video:", st.err)
                if not shown and bridgeCfg() then v:close(); return bridgeVideo(url, title) end
                status = "Can't play this video: " .. tostring(st.err); UIManager:setDirty(v, "ui"); return
            end
            local pts = h:take(frame)
            local was = status
            status = (st.state == "ended" and "▶ tap to replay") or (not shown and "Loading video…") or ""
            if pts then
                shown = true
                status = st.state == "ended" and status or ""
                UIManager:setDirty(v, colour and "ui" or "fast", board.dimen)
            elseif status ~= was then
                setPP(); UIManager:setDirty(v, "ui", board.dimen)
            end
            UIManager:scheduleIn(colour and 0.25 or 0.12, tick)
        end
        UIManager:show(v, "full")
        UIManager:scheduleIn(0.3, tick)
    end
    -- the PC bridge (tools/cc-bridge.py) turns the video into JPEG frames with ffmpeg
    bridgeVideo = function(url, title)
        local cc = bridgeCfg()
        if not cc then return info("Videos are converted by your PC: set up the Claude Code app's bridge first (address + token).", 5) end
        load("Preparing video on the PC…", function() return bridgePost(cc, "/api/video/start", { url = url, fps = 3, width = W }) end, function(job)
            local v = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = H } }
            v.key_events = { Close = { { "Back" } } }
            local cur, n, playing, alive, colour = nil, 1, true, true, true
            local status = "Preparing video…"
            local fps = job.fps or 3
            local base = string.format("http://%s:%d/api/video/frame?id=%s&n=", cc.host, tonumber(cc.port) or 8765, job.id)
            local auth = { Authorization = "Bearer " .. cc.token }
            local tb = TitleBar:new{ width = W, fullscreen = true, title = (title or "Video"):sub(1, 60), subtitle = "no sound · frames from your PC",
                close_callback = function() v:close() end }
            local buttons, area_h, board, tick
            local function setPP() pcall(K.setBtn, buttons:getButtonById("pp"), playing and "‖ Pause" or "▶ Play") end
            local function toggle()
                if not playing and status == "end" then n = 1; status = "" end
                playing = not playing
                setPP()
                UIManager:setDirty(v, "ui")
                if playing then UIManager:scheduleIn(0.05, tick) end
            end
            buttons = ButtonTable:new{ width = W - Screen:scaleBySize(8), sep_width = 0, buttons = {{
                { text = "‖ Pause", id = "pp", callback = toggle },
                { text = "⟲ Restart", callback = function() n = 1; status = ""; if not playing then toggle() end end },
                { text = "Colour ✓", id = "col", callback = function()
                    colour = not colour
                    pcall(K.setBtn, buttons:getButtonById("col"), colour and "Colour ✓" or "Fast (B/W)")
                    UIManager:setDirty(v, "full")
                end },
                { text = "✕ Close", callback = function() v:close() end },
            }} }
            area_h = H - tb:getHeight() - buttons:getSize().h
            board = K.board(W, area_h, function(_, bb, x, y)
                K.fill(bb, x, y, W, area_h, K.BLACK)
                if cur then
                    local iw, ih = cur:getWidth(), cur:getHeight()
                    bb:blitFrom(cur, x + math.floor((W - iw) / 2), y + math.floor((area_h - ih) / 2), 0, 0, iw, ih)
                end
                if status ~= "" and status ~= "end" then K.drawText(bb, status, 34, x, y + area_h - 90, W, 80, K.WHITE, true) end
                if status == "end" then K.drawText(bb, "▶ tap to replay", 40, x, y + area_h - 100, W, 90, K.WHITE, true) end
            end, function() toggle() end)
            v[1] = FrameContainer:new{ width = W, height = H, padding = 0, margin = 0, bordersize = 0,
                background = Blitbuffer.COLOR_BLACK, VerticalGroup:new{ align = "center", tb, board, buttons } }
            function v:close()
                alive = false
                if cur then pcall(cur.free, cur); cur = nil end
                UIManager:close(self, "full")
            end
            function v:onClose() self:close() return true end
            local socket = require("socket")
            local waits = 0
            tick = function()
                if not alive or not playing then return end
                local t0 = socket.gettime()
                local data, err = K.fetch(base .. n, auth)
                if data then
                    waits = 0
                    local bb = decode(data, W, area_h)
                    if bb then
                        if cur then pcall(cur.free, cur) end
                        cur, status = bb, ""
                        n = n + 1
                        UIManager:setDirty(v, colour and "ui" or "fast", board.dimen)
                    end
                elseif err == "HTTP 202" then
                    waits = waits + 1
                    if not cur then status = "Preparing video on the PC…" ; UIManager:setDirty(v, "ui", board.dimen) end
                    if waits > 120 then status = "The PC is too slow to prepare this video."; playing = false; setPP(); UIManager:setDirty(v, "ui") return end
                elseif err == "HTTP 410" then
                    if n == 1 then status = "This video couldn't be converted." else status = "end" end
                    playing = false
                    setPP()
                    UIManager:setDirty(v, "ui")
                    return
                else
                    status = "Lost the PC: " .. tostring(err)
                    playing = false
                    setPP()
                    UIManager:setDirty(v, "ui")
                    return
                end
                local spent = socket.gettime() - t0
                UIManager:scheduleIn(math.max(0.05, (data and 1 / fps or 0.5) - spent), tick)
            end
            UIManager:show(v, "full")
            UIManager:scheduleIn(0.3, tick)
        end)
    end

    -- media of one post: the thread page knows the big gallery / preview URLs
    local function openMedia(p)
        load("Loading post…", function()
            local html, err = N.page(p.permalink:gsub("^https?://[^/]+", "") .. "?limit=1")
            if not html then
                -- the feed already knows a picture for most posts: show that instead of an error
                if p.thumb then return { post = { images = { p.thumb }, media = p.media } } end
                return nil, "Post page: " .. tostring(err)
            end
            return P.thread(html)
        end, function(T)
            local tp = T.post or {}
            if (tp.media == "video" or p.media == "video") and tp.video and (tp.video.hls or tp.video.mp4) and (nativeV() or bridgeCfg()) then
                return playVideo(tp.video.hls or tp.video.mp4, p.title)
            end
            local urls = tp.images or {}
            if #urls == 0 and p.thumb then urls = { p.thumb } end
            local t = p.title or ""
            if tp.media == "video" or p.media == "video" then t = "▶ video (poster) · " .. t end
            showMedia(urls, t:sub(1, 70))
        end)
    end

    -- a full-screen text page with a button table (thread, inbox, account help)
    local function textPage(o)
        local view = InputContainer:extend{}
        local v = view:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = H } }
        local stw
        local buttons = ButtonTable:new{ width = W - Screen:scaleBySize(8), sep_width = 0, buttons = o.buttons(v) }
        function v:build(text)
            o.text = text or o.text
            local tb = TitleBar:new{ width = W, fullscreen = true, title = o.title, subtitle = o.subtitle,
                close_callback = function() v:close() end }
            stw = ScrollTextWidget:new{
                text = o.text, face = Font:getFace("cfont", font_size), width = W - Screen:scaleBySize(16),
                height = H - tb:getHeight() - buttons:getSize().h, dialog = v, justified = false,
                scroll_bar_width = Screen:scaleBySize(6), text_scroll_span = Screen:scaleBySize(8),
            }
            v[1] = FrameContainer:new{ width = W, height = H, padding = 0, margin = 0, bordersize = 0,
                background = Blitbuffer.COLOR_WHITE,
                VerticalGroup:new{ align = "center", tb, FrameContainer:new{ padding = 0, padding_left = Screen:scaleBySize(8),
                    bordersize = 0, stw }, buttons } }
            UIManager:setDirty(v, "ui")
        end
        function v:top() stw:scrollToRatio(0); UIManager:setDirty(v, "ui") end
        function v:close() UIManager:close(self, "full"); if o.on_close then o.on_close() end end
        function v:onClose() self:close(); return true end
        v:build()
        UIManager:show(v, "full")
        return v
    end

    -- ------------------------------------------------------------ thread
    local openThread
    local function renderThread(T)
        local p = T.post or {}
        local out, refs = {}, {}
        out[#out + 1] = p.title or ""
        out[#out + 1] = string.format("r/%s · u/%s · %s · %s points · %s comments%s",
            p.sub or "?", p.author or "?", ago(p.time), num(p.score), num(p.comments),
            p.likes == 1 and " · ▲ you" or (p.likes == -1 and " · ▼ you" or ""))
        if p.url and not p.is_self then out[#out + 1] = "→ " .. p.url end
        if p.media == "video" then out[#out + 1] = "▶ Video post: tap ▶ Media to play it (no sound; your PC converts it)"
        elseif p.images and #p.images > 0 then out[#out + 1] = "▣ " .. #p.images .. " picture" .. (#p.images > 1 and "s" or "") .. ": tap Media" end
        if p.selftext and p.selftext ~= "" then out[#out + 1] = "\n" .. p.selftext end
        if p.links and #p.links > 0 then
            out[#out + 1] = ""
            for i, l in ipairs(p.links) do out[#out + 1] = "[" .. i .. "] " .. l end
        end
        out[#out + 1] = "\n━━━━━━━━━━━━━━━━━━━━"
        for _, c in ipairs(T.comments) do
            refs[#refs + 1] = c
            local n = #refs
            local bar = string.rep("│ ", math.min(c.depth, 8))
            if c.kind == "morechildren" then
                out[#out + 1] = bar .. "#" .. n .. " ⊕ " .. (c.more or "load more comments")
            else
                local mark = c.likes == 1 and " ▲" or (c.likes == -1 and " ▼" or "")
                local npic = 0
                for _, l in ipairs(c.links or {}) do if isPicture(l) then npic = npic + 1 end end
                out[#out + 1] = "\n" .. bar .. "#" .. n .. "  " .. c.author .. (c.op and " (OP)" or "") ..
                    " · " .. (c.score and (c.score .. " pts") or "•") .. " · " .. ago(c.time) .. mark ..
                    (npic > 0 and ("  ▣ picture: #… " .. n) or "")
                local body = c.body or "[collapsed]"
                for line in (body .. "\n"):gmatch("([^\n]*)\n") do out[#out + 1] = bar .. line end
            end
        end
        if #T.comments == 0 then out[#out + 1] = "\n(no comments yet)" end
        return table.concat(out, "\n"), refs
    end

    function openThread(permalink, sort)
        local path = permalink:gsub("^https?://[^/]+", "")
        local q = "?limit=200" .. (sort and ("&sort=" .. sort) or "")
        load("Loading thread…", function()
            local html, err = N.page(path .. q)
            if not html then return nil, err end
            return P.thread(html)
        end, function(T)
            local text, refs = renderThread(T)
            local p = T.post or {}
            local page
            local function pickComment(cb)
                ask("Comment number (#)", "", function(s)
                    local c = refs[tonumber(s) or 0]
                    if not c then return info("No comment #" .. tostring(s), 2) end
                    cb(c)
                end)
            end
            local function voteOn(name, dir, after)
                load("Voting…", function() return N.vote(name, dir) end, function()
                    info(dir == 1 and "▲ upvoted" or (dir == -1 and "▼ downvoted" or "vote removed"), 1)
                    if after then after() end
                end)
            end
            local function replyTo(name, who)
                ask("Reply to " .. who, "", function(s)
                    if s:gsub("%s", "") == "" then return end
                    load("Sending…", function() return N.reply(name, s) end, function()
                        info("Reply posted.", 2)
                        UIManager:close(page); openThread(permalink, sort)
                    end)
                end, true)
            end
            local function commentMenu(c)
                if c.kind == "morechildren" then
                    if c.parent_permalink then return openThread(c.parent_permalink, sort) end
                    return info("Open the post on the web to see these.", 3)
                end
                local dlg
                local function b(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
                local list = {
                    b("▲ Upvote", function() voteOn(c.name, c.likes == 1 and 0 or 1) end),
                    b("▼ Downvote", function() voteOn(c.name, c.likes == -1 and 0 or -1) end),
                    b("Reply", function() replyTo(c.name, c.author) end),
                    b("Open this sub-thread", function() openThread(c.permalink, sort) end),
                }
                local pics = {}
                for _, l in ipairs(c.links or {}) do if isPicture(l) then pics[#pics + 1] = pictureURL(l) end end
                if #pics > 0 then
                    table.insert(list, 1, b("▣ Show picture" .. (#pics > 1 and ("s (" .. #pics .. ")") or ""), function() showMedia(pics, c.author) end))
                end
                for i, l in ipairs(c.links or {}) do
                    if i > 6 then break end
                    list[#list + 1] = b("Link [" .. i .. "] " .. l:sub(1, 40), function() K.web(l) end)
                end
                dlg = ButtonDialog:new{ title = c.author .. " · #" .. (function()
                    for i, r in ipairs(refs) do if r == c then return i end end return "?" end)(), buttons = list }
                UIManager:show(dlg)
            end
            local function postMenu()
                local dlg
                local function b(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
                local list = {
                    b("Reply to the post", function() replyTo(p.name, "the post") end),
                    b("Save post", function()
                        load("Saving…", function() return N.save_(p.name, true) end, function() info("Saved.", 1) end)
                    end),
                    b("Sort comments…", function()
                        local sd
                        local opts = {}
                        for _, so in ipairs({ "confidence", "top", "new", "controversial", "old", "qa" }) do
                            opts[#opts + 1] = {{ text = so == "confidence" and "best" or so, callback = function()
                                UIManager:close(sd); UIManager:close(page); openThread(permalink, so)
                            end }}
                        end
                        sd = ButtonDialog:new{ title = "Sort comments", buttons = opts }
                        UIManager:show(sd)
                    end),
                    b("r/" .. (p.sub or "?"), function()
                        UIManager:close(page)
                        if _G.KT_OR_GOTO then _G.KT_OR_GOTO(p.sub) end
                    end),
                }
                if p.url and not p.is_self then
                    list[#list + 1] = b("Open link in Lite Web", function() K.web(p.url) end)
                end
                for i, l in ipairs(p.links or {}) do
                    if i > 8 then break end
                    list[#list + 1] = b("Link [" .. i .. "] " .. l:sub(1, 40), function() K.web(l) end)
                end
                list[#list + 1] = b("Text size: " .. font_size .. " → smaller", function()
                    font_size = math.max(13, font_size - 2); st:saveSetting("font_size", font_size); st:flush(); page:build()
                end)
                list[#list + 1] = b("Text size: " .. font_size .. " → bigger", function()
                    font_size = math.min(30, font_size + 2); st:saveSetting("font_size", font_size); st:flush(); page:build()
                end)
                dlg = ButtonDialog:new{ title = p.title and p.title:sub(1, 60) or "Post", buttons = list }
                UIManager:show(dlg)
            end
            page = textPage{
                title = "r/" .. (p.sub or "reddit"), subtitle = (p.comments or #refs) .. " comments",
                text = text,
                buttons = function(v)
                    return {
                        {
                            { text = p.likes == 1 and "▲ Up ✓" or "▲ Up", callback = function()
                                voteOn(p.name, p.likes == 1 and 0 or 1, function() p.likes = p.likes == 1 and 0 or 1 end)
                            end },
                            { text = "▼ Down", callback = function()
                                voteOn(p.name, p.likes == -1 and 0 or -1, function() p.likes = p.likes == -1 and 0 or -1 end)
                            end },
                            { text = "Reply", callback = function() replyTo(p.name, "the post") end },
                            { text = "#…", callback = function() pickComment(commentMenu) end },
                        },
                        {
                            { text = (p.media == "video" and "▶ Media" or "▣ Media") .. ((p.images and #p.images > 1) and (" " .. #p.images) or ""),
                              enabled = (p.images and #p.images > 0) or p.video ~= nil, callback = function()
                                  if p.video and (p.video.hls or p.video.mp4) and (nativeV() or bridgeCfg()) then return playVideo(p.video.hls or p.video.mp4, p.title) end
                                  showMedia(p.images, (p.title or ""):sub(1, 70))
                              end },
                            { text = "▲ Top", callback = function() v:top() end },
                            { text = "⟳", callback = function() UIManager:close(page); openThread(permalink, sort) end },
                            { text = "More…", callback = postMenu },
                        },
                    }
                end,
            }
        end)
    end

    -- ------------------------------------------------------------ inbox
    local function openInbox()
        load("Loading inbox…", function()
            local html, err = N.page("/message/inbox/")
            if not html then return nil, err end
            return P.thread(html)
        end, function(T)
            local out, refs = {}, {}
            for _, c in ipairs(T.comments) do
                if c.kind ~= "morechildren" then
                    refs[#refs + 1] = c
                    out[#out + 1] = string.format("#%d  %s · %s%s\n%s\n", #refs, c.author, ago(c.time),
                        c.subject and (" · " .. c.subject) or "", c.body or "")
                end
            end
            if #refs == 0 then out[1] = "Your inbox is empty." end
            textPage{
                title = "Inbox", subtitle = N.user and ("u/" .. N.user) or nil, text = table.concat(out, "\n"),
                buttons = function(v)
                    return {{
                        { text = "Reply to #…", callback = function()
                            ask("Message number (#)", "", function(s)
                                local c = refs[tonumber(s) or 0]
                                if not c then return info("No #" .. tostring(s), 2) end
                                ask("Reply to " .. c.author, "", function(txt)
                                    if txt:gsub("%s", "") == "" then return end
                                    load("Sending…", function() return N.reply(c.name, txt) end, function() info("Sent.", 2) end)
                                end, true)
                            end)
                        end },
                        { text = "Open #…", callback = function()
                            ask("Message number (#)", "", function(s)
                                local c = refs[tonumber(s) or 0]
                                if c and c.permalink then openThread(c.permalink) else info("No thread for that one.", 2) end
                            end)
                        end },
                        { text = "▲ Top", callback = function() v:top() end },
                    }}
                end,
            }
        end)
    end

    -- ------------------------------------------------------------ account
    local showFeed
    local function account()
        local dlg
        local function b(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
        local list = {
            b("Import cookies.txt from the Kobo", function()
                local n = N.importCookieFile()
                if n == 0 then
                    return K.viewer("Cookie import", table.concat({
                        "No cookies.txt found in " .. dir .. ".",
                        "",
                        "On the PC, sign in at old.reddit.com in Firefox or Chrome, plug in the Kobo, then run:",
                        "",
                        "  python3 tools/kobo-cookies.py reddit",
                        "",
                        "It copies only your reddit.com cookies to .kobotools/oldreddit/cookies.txt.",
                        "Or save a Netscape cookies.txt there yourself (any cookie-export add-on).",
                    }, "\n"), { font_size = 20 })
                end
                info(n .. " cookie(s) imported.", 2)
                showFeed()
            end),
            b("Sign in with password (Reddit often refuses this)", function()
                ask("Reddit username", N.user or "", function(user)
                    if user == "" then return end
                    local dlg2
                    dlg2 = InputDialog:new{ title = "Password for u/" .. user, text_type = "password", buttons = {{
                        { text = "Cancel", id = "close", callback = function() UIManager:close(dlg2) end },
                        { text = "Sign in", is_enter_default = true, callback = function()
                            local pw = dlg2:getInputText(); UIManager:close(dlg2)
                            load("Signing in…", function() return N.login(user, pw) end, function(who)
                                info("Signed in as u/" .. who, 2); showFeed()
                            end)
                        end },
                    }} }
                    UIManager:show(dlg2); dlg2:onShowKeyboard()
                end)
            end),
        }
        if N.hasCookie() or N.user then
            list[#list + 1] = b("Sign out (forget cookies)", function() N.signOut(); info("Signed out.", 1); showFeed() end)
        end
        dlg = ButtonDialog:new{ title = N.user and ("Signed in as u/" .. N.user) or "Not signed in", buttons = list }
        UIManager:show(dlg)
    end

    -- ------------------------------------------------------------ feed
    local menu, makeFeedView
    local SORTS = { "hot", "new", "top", "rising", "controversial" }
    local function feedPath(after, count)
        local base = feed.sub and ("/r/" .. feed.sub .. "/") or "/"
        local path = base .. (feed.sort ~= "hot" and (feed.sort .. "/") or "")
        local qs = {}
        if feed.sort == "top" or feed.sort == "controversial" then qs[#qs + 1] = "t=" .. (feed.period or "day") end
        if after then qs[#qs + 1] = "count=" .. count .. "&after=" .. after end
        return path .. (#qs > 0 and ("?" .. table.concat(qs, "&")) or "")
    end
    local function feedTitle()
        if feed.foryou then return "★ For You" end
        return (feed.sub and ("r/" .. feed.sub) or "Front page") .. " · " .. feed.sort
    end
    local function postActions(p)
        local dlg
        local function b(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
        local list = {
            b("Open comments", function() FY:signal(p, "open"); openThread(p.permalink) end),
            b("♥ More like this", function() FY:signal(p, "more"); info("More from r/" .. (p.sub or "?"), 1) end),
            b("✕ Less like this", function() FY:signal(p, "less"); info("Less from r/" .. (p.sub or "?"), 1) end),
            b("▲ Upvote", function() FY:signal(p, "up"); load("Voting…", function() return N.vote(p.name, 1) end, function() info("▲", 1) end) end),
            b("▼ Downvote", function() FY:signal(p, "down"); load("Voting…", function() return N.vote(p.name, -1) end, function() info("▼", 1) end) end),
            b("r/" .. (p.sub or "?"), function() feed.sub = p.sub; feed.foryou = nil; showFeed() end),
        }
        if p.media then table.insert(list, 2, b(p.media == "video" and "▶ Video poster" or "▣ Show pictures", function() openMedia(p) end)) end
        if p.url and not p.is_self then list[#list + 1] = b("Open link in Lite Web", function() K.web(p.url) end) end
        dlg = ButtonDialog:new{ title = p.title:sub(1, 80), buttons = list }
        UIManager:show(dlg)
    end

    -- ------------------------------------------------------------ card feed (thumbnails)
    local CARDS = 5  -- per page; 3 big ones in For You
    local function pic(p) return feed.foryou and p.big or p.thumb end
    local cancel_pics, cancel_more -- running background jobs
    local fy_wait = false          -- "next" was tapped before more posts had arrived
    local view       -- the feed widget (nil when closed)
    local thumbs = {} -- url -> BlitBuffer (or false when it failed)
    local function freeThumbs()
        for _, bb in pairs(thumbs) do if bb and bb.free then pcall(bb.free, bb) end end
        thumbs = {}
    end
    local function wrapLines(text, px, w, maxl, bold)
        local lines, line = {}, ""
        for wd in tostring(text):gmatch("%S+") do
            local try = line == "" and wd or (line .. " " .. wd)
            if K.textWidth(try, px, bold) > w and line ~= "" then
                lines[#lines + 1] = line
                line = wd
                if #lines == maxl then break end
            else line = try end
        end
        if #lines < maxl and line ~= "" then lines[#lines + 1] = line
        elseif #lines == maxl then
            local last = lines[maxl]
            while #last > 1 and K.textWidth(last .. "…", px, bold) > w do last = last:sub(1, -2) end
            lines[maxl] = last .. "…"
        end
        return lines
    end
    local function mainMenu()
        local dlg
        local function b(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
        local list = {
            b("★ For You", function() feed.foryou = true; showFeed() end),
            b("Front page", function() feed.sub = nil; feed.foryou = nil; showFeed() end),
            b("Go to r/…", function()
                ask("Subreddit", "", function(s)
                    s = s:gsub("^%s*/?r/", ""):gsub("[^%w_]", "")
                    if s ~= "" then feed.sub = s; feed.foryou = nil; showFeed() end
                end)
            end),
            b("My subreddits (" .. #subs .. ")", function()
                local items = {}
                local sm
                for _, s in ipairs(subs) do
                    items[#items + 1] = { text = "r/" .. s, callback = function() UIManager:close(sm); feed.sub = s; feed.foryou = nil; showFeed() end }
                end
                if #items == 0 then items[1] = { text = "(open the front page once while signed in)" } end
                sm = K.menu{ title = "My subreddits", items = items, per_page = 12 }
            end),
            b("Sort: " .. feed.sort .. " →", function()
                local sd
                local opts = {}
                for _, so in ipairs(SORTS) do
                    opts[#opts + 1] = {{ text = so, callback = function()
                        UIManager:close(sd); feed.sort = so; feed.foryou = nil; showFeed()
                    end }}
                end
                for _, per in ipairs({ "day", "week", "month", "year", "all" }) do
                    opts[#opts + 1] = {{ text = "top of the " .. per, callback = function()
                        UIManager:close(sd); feed.sort = "top"; feed.period = per; feed.foryou = nil; showFeed()
                    end }}
                end
                sd = ButtonDialog:new{ title = "Sort", buttons = opts }
                UIManager:show(sd)
            end),
            b("Inbox" .. (N.mail and "  ✉ new" or ""), openInbox),
            b("Account: " .. (N.user and ("u/" .. N.user) or "not signed in"), account),
            b("Refresh", function() showFeed() end),
        }
        if feed.foryou then
            list[#list + 1] = b("Reset what For You learned", function()
                UIManager:show(require("ui/widget/confirmbox"):new{ text = "Forget your interests and the posts you've seen?", ok_text = "Forget",
                    ok_callback = function()
                        FY = FYM.new({}); os.remove(dir .. "/pool.json")
                        fyst:saveSetting("state", FY:state()); fyst:flush()
                        showFeed()
                    end })
            end)
        end
        dlg = ButtonDialog:new{ title = "Old Reddit", buttons = list }
        UIManager:show(dlg)
    end

    function makeFeedView(title, L, count)
        local v = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = H } }
        v.key_events = { Close = { { "Back" } } }
        local posts, page, after, total = {}, 1, nil, 0
        local tb, board, buttons
        local pages = function() return math.max(1, math.ceil(#posts / CARDS)) end
        local bh -- board height
        local function cardGeom(i, bw)
            local ch = math.floor(bh / CARDS)
            local y = (i - 1) * ch
            local tw = math.floor(bw * (feed.foryou and 0.46 or 0.27))
            local p = posts[(page - 1) * CARDS + i]
            if feed.foryou and p and not pic(p) then tw = 0 end -- a text post uses the whole width
            return y, ch, tw
        end
        local function paint(bb, x, y, bw)
            K.fill(bb, x, y, bw, bh, K.WHITE)
            for i = 1, CARDS do
                local p = posts[(page - 1) * CARDS + i]
                if not p then break end
                local cy, ch, tw = cardGeom(i, bw)
                cy = y + cy
                local pad = 10
                -- thumbnail box
                local bx, by, bw2, bh2 = x + pad, cy + pad, tw, ch - 2 * pad
                local t = pic(p) and thumbs[pic(p)]
                if tw == 0 then bw2 = -6
                elseif t then
                    K.fill(bb, bx, by, bw2, bh2, K.GRAY_E)
                    local iw, ih = t:getWidth(), t:getHeight()
                    bb:blitFrom(t, bx + math.floor((bw2 - iw) / 2), by + math.floor((bh2 - ih) / 2), 0, 0, iw, ih)
                else
                    K.rrect(bb, bx, by, bw2, bh2, K.GRAY_E, 10)
                    local glyph = p.is_self and "¶" or (p.media and "▣" or "↗")
                    K.drawText(bb, glyph, 54, bx, by, bw2, bh2, K.GRAY, true)
                end
                if p.media and tw > 0 then
                    local badge = p.media == "video" and "▶" or (p.media == "gallery" and "▣▣" or "▣")
                    local s = 46
                    K.rrect(bb, bx + 6, by + bh2 - s - 6, s + (p.media == "gallery" and 22 or 0), s, K.BLACK, 8)
                    K.drawText(bb, badge, 26, bx + 6, by + bh2 - s - 6, s + (p.media == "gallery" and 22 or 0), s, K.WHITE, true)
                end
                -- text
                local tx = bx + bw2 + 16
                local twid = x + bw - tx - pad
                local fpx = math.floor(ch * (feed.foryou and 0.092 or 0.135))
                local lines = wrapLines((p.stickied and "★ " or "") .. (p.nsfw and "[nsfw] " or "") .. p.title, fpx, twid, feed.foryou and (tw == 0 and 3 or 6) or 3, true)
                local ly = by
                for _, ln in ipairs(lines) do K.drawTextL(bb, ln, fpx, tx, ly, K.BLACK, true); ly = ly + math.floor(fpx * 1.28) end
                local meta = (feed.sub and "" or ("r/" .. (p.sub or "?") .. " · ")) .. ago(p.time) ..
                    ((p.domain and not p.is_self and not p.domain:find("reddit") and not p.domain:find("redd%.it")) and (" · " .. p.domain) or "")
                local mpx = math.floor(fpx * 0.82)
                if feed.foryou and p.excerpt then
                    local epx = math.floor(fpx * 0.86)
                    local room = by + bh2 - math.floor(mpx * 2.9) - ly - 8
                    local nl = math.floor(room / math.floor(epx * 1.3))
                    if nl > 0 then
                        ly = ly + 8
                        for _, ln in ipairs(wrapLines(p.excerpt, epx, twid, nl)) do
                            K.drawTextL(bb, ln, epx, tx, ly, K.DARK); ly = ly + math.floor(epx * 1.3)
                        end
                    end
                end
                K.drawTextL(bb, meta, mpx, tx, by + bh2 - math.floor(mpx * 2.6), K.DARK)
                K.drawTextL(bb, string.format("%s %s   ◆ %s comments", p.likes == 1 and "▲" or (p.likes == -1 and "▼" or "△"), num(p.score), num(p.comments)) .. (p.touched == "more" and "   ♥" or (p.touched == "less" and "   ✕" or "")),
                    mpx, tx, by + bh2 - math.floor(mpx * 1.3), K.C.orange, true)
                if i < CARDS then K.fill(bb, x + pad, cy + ch - 1, bw - 2 * pad, 2, K.LIGHT) end
            end
            if #posts == 0 then K.drawText(bb, "(nothing here)", 34, x, y, bw, bh, K.DARK) end
        end
        local function hitPost(px, py, bw)
            local ch = math.floor(bh / CARDS)
            local i = math.floor(py / ch) + 1
            local p = posts[(page - 1) * CARDS + i]
            if not p then return end
            local _, _, tw = cardGeom(i, bw)
            return p, tw > 0 and px < tw + 20
        end
        -- pictures of this page and the next, fetched in the background; older ones are freed
        local function fetchThumbs()
            if not view then return end
            local want, todo = {}, {}
            for i = (page - 2) * CARDS + 1, (page + 1) * CARDS do
                local p = posts[i]
                local u = p and pic(p)
                if u then
                    want[u] = true
                    if i > (page - 1) * CARDS and thumbs[u] == nil then todo[#todo + 1] = u end
                end
            end
            for u, bb in pairs(thumbs) do
                if not want[u] then if bb then pcall(bb.free, bb) end; thumbs[u] = nil end
            end
            if cancel_pics then cancel_pics(); cancel_pics = nil end
            if #todo == 0 then return end
            -- one job per picture, in reading order, so the visible page fills first
            local fy = feed.foryou
            local ch = math.floor(bh / CARDS)
            local tw = math.floor(W * (fy and 0.46 or 0.27))
            local function nextPic(k)
                local u = todo[k]
                if not u then cancel_pics = nil; return end
                cancel_pics = N.background(function() return (N.image(u)) end, function(b)
                    if not view or feed.foryou ~= fy then return end
                    thumbs[u] = b and decode(b, tw, ch - 20, true) or false
                    local visible = false
                    for i = (page - 1) * CARDS + 1, page * CARDS do
                        if posts[i] and pic(posts[i]) == u then visible = true end
                    end
                    if visible and thumbs[u] then UIManager:setDirty(v, "ui") end
                    nextPic(k + 1)
                end)
            end
            nextPic(1)
        end
        local turns = 0
        local function refresh(full)
            K.setBtn(buttons:getButtonById("pg"), feed.foryou and tostring(page)
                or string.format("%d / %d%s", page, pages(), after and "+" or ""))
            UIManager:setDirty(v, full and "full" or "ui")
            UIManager:scheduleIn(0.1, fetchThumbs)
        end
        -- For You: keep this page and the next one picked, and the pool filled
        local function fySaved()
            fyst:saveSetting("state", FY:state()); fyst:flush()
            local list = {}
            for i, p in ipairs(posts) do if not p.was_shown and i > (page - 1) * CARDS then list[#list + 1] = p end end
            for _, p in ipairs(FY.pool) do if #list < 60 then list[#list + 1] = p end end
            local okj, js = pcall(require("rapidjson").encode, { time = os.time(), posts = list })
            local f = okj and io.open(dir .. "/pool.json", "w")
            if f then f:write(js); f:close() end
        end
        local function fyMore()
            if cancel_more or #FY.pool >= 30 or FY.dry >= 6 then return end
            local path, stream = FY:nextPath(N.user ~= nil)
            cancel_more = N.background(function()
                local html, err = N.page(path)
                if not html then return require("rapidjson").encode({ error = tostring(err) }) end
                local Lst = P.listing(html)
                return require("rapidjson").encode({ posts = Lst.posts, after = Lst.after })
            end, function(data)
                cancel_more = nil
                if not view or not feed.foryou then return end
                local okj, r = pcall(require("rapidjson").decode, data or "")
                if okj and type(r) == "table" and r.posts then
                    FY:add(r.posts, r.after, stream)
                    v:fyFill()
                    if fy_wait and #posts > page * CARDS then fy_wait = false; v:fyNext()
                    elseif FY.dry < 6 then UIManager:scheduleIn(3, function() if view and feed.foryou then fyMore() end end) end
                    if fy_wait and FY.dry >= 6 then fy_wait = false; info("You're all caught up. New posts keep coming: try again in a bit.", 4) end
                else
                    if fy_wait then fy_wait = false; info("Couldn't load more posts" .. (okj and type(r) == "table" and r.error and (": " .. r.error) or "") .. ".\nTap Next to try again.", 4) end
                end
            end)
        end
        function v:fyFill()
            while #posts < (page + 1) * CARDS do
                local p = FY:pick()
                if not p then break end
                posts[#posts + 1] = p
            end
            fyMore()
        end
        local function fyShown()
            for i = (page - 1) * CARDS + 1, page * CARDS do if posts[i] then FY:shown(posts[i]) end end
        end
        function v:fyNext()
            for i = (page - 1) * CARDS + 1, page * CARDS do if posts[i] then FY:signal(posts[i], "skip") end end
            page = page + 1
            self:fyFill(); fyShown()
            turns = turns + 1
            refresh(turns % 8 == 0)
            if turns % 4 == 0 then fySaved() end
        end
        local function go(d)
            local np = page + d
            if np < 1 then return end
            if feed.foryou and d > 0 then
                if posts[page * CARDS + 1] then return v:fyNext() end
                if FY.dry >= 6 then FY.dry = 0 end
                fy_wait = true
                info("Finding more posts…", 2)
                return require("ui/network/manager"):runWhenOnline(fyMore)
            end
            if np > pages() then
                if after then showFeed(after, total) end
                return
            end
            page = np
            refresh()
        end
        tb = TitleBar:new{ width = W, fullscreen = true, title = title, left_icon = "appbar.menu",
            left_icon_tap_callback = function() mainMenu() end, close_callback = function() v:close() end }
        buttons = ButtonTable:new{ width = W - Screen:scaleBySize(8), sep_width = 0, buttons = {{
            { text = "‹ Prev", callback = function() go(-1) end },
            { text = "1 / 1", id = "pg", callback = function() mainMenu() end },
            { text = "Next ›", callback = function() go(1) end },
        }} }
        bh = H - tb:getHeight() - buttons:getSize().h
        board = K.board(W, bh, function(_, bb, x, y) paint(bb, x, y, W) end,
            function(_, px, py)
                local p, onThumb = hitPost(px, py, W)
                if not p then return end
                if onThumb and p.media then FY:signal(p, "media"); openMedia(p)
                else FY:signal(p, "open"); openThread(p.permalink) end
            end,
            function(_, px, py) local p = hitPost(px, py, W) if p then postActions(p) end end)
        v[1] = FrameContainer:new{ width = W, height = H, padding = 0, margin = 0, bordersize = 0,
            background = Blitbuffer.COLOR_WHITE, VerticalGroup:new{ align = "center", tb, board, buttons } }
        v.ges_events = { Swipe = { require("ui/gesturerange"):new{ ges = "swipe", range = v.dimen } } }
        function v:onSwipe(_, ges)
            if ges.direction == "west" then go(1) elseif ges.direction == "east" then go(-1) end
            return true
        end
        function v:setListing(t, Lst, cnt)
            tb:setTitle(t)
            if cancel_pics then cancel_pics(); cancel_pics = nil end
            freeThumbs()
            CARDS = feed.foryou and 3 or 5
            fy_wait = false
            if feed.foryou then
                posts, after, total, page = {}, nil, 0, 1
                self:fyFill(); fyShown(); refresh(true); fySaved()
                return
            end
            posts, after, total, page = Lst.posts, Lst.after, cnt + #Lst.posts, 1
            refresh(true)
        end
        function v:close()
            if feed.foryou then fySaved() else fyst:saveSetting("state", FY:state()); fyst:flush() end
            if cancel_pics then cancel_pics(); cancel_pics = nil end
            if cancel_more then cancel_more(); cancel_more = nil end
            UIManager:close(self, "full")
            view = nil
            freeThumbs()
            _G.KT_OR_GOTO = nil
            on_close()
        end
        function v:onClose() self:close() return true end
        UIManager:show(v, "full")
        view = v
        v:setListing(title, L, count)
        return v
    end

    local good_feed = { sub = nil, sort = "hot" } -- last feed that loaded (kept when a new one fails)
    local function showForYou()
        local function open()
            st:saveSetting("feed", feed); st:flush()
            local title = feedTitle() .. (N.mail and "  ✉" or "")
            if view then view:setListing(title, {}, 0) else makeFeedView(title, {}, 0) end
        end
        FY.dry = 0
        -- posts left over from last time: start at once, newer ones load behind it
        if #FY.pool == 0 then
            local f = io.open(dir .. "/pool.json", "r")
            local js = f and f:read("*a")
            if f then f:close() end
            local okj, r = pcall(require("rapidjson").decode, js or "")
            if okj and type(r) == "table" and type(r.posts) == "table" and os.time() - (tonumber(r.time) or 0) < 6 * 3600 then
                FY:add(r.posts)
            end
        end
        if #FY.pool >= 6 then return require("ui/network/manager"):runWhenOnline(open) end
        local path, stream = FY:nextPath(N.user ~= nil or N.hasCookie())
        K.work("Finding posts for you…", function()
            local html, err = N.page(path)
            if not html then return nil, err end
            local s = P.subs(html)
            if N.user and #s > 0 then subs = s; st:saveSetting("subs", subs) end
            return P.listing(html)
        end, function(L, err)
            if L ~= nil then FY:add(L.posts, L.after, stream) end
            if #FY.pool > 0 or (L ~= nil and view) then return open() end
            feed.foryou = nil
            if L == nil then info("For You: " .. tostring(err or "Failed"), 5) end
            if view == nil then showFeed(); feed.foryou = true; st:saveSetting("feed", feed); feed.foryou = nil end
        end)
    end
    function showFeed(after, count)
        if feed.foryou then return showForYou() end
        K.work("Loading " .. feedTitle() .. "…", function()
            local html, err = N.page(feedPath(after, count))
            if not html then return nil, err end
            local L = P.listing(html)
            local s = P.subs(html)
            if N.user and #s > 0 then subs = s; st:saveSetting("subs", subs) end
            return L
        end, function(L, err)
            if L == nil then
                -- a subreddit that doesn't exist / is private / banned: never remember it, go back to
                -- the last feed that worked (or the front page), so the app can't get stuck on it
                local bad = feed.sub
                local okf = good_feed
                if view == nil or (okf.sub == bad) then okf = { sub = nil, sort = "hot" } end
                feed.sub, feed.sort, feed.period = okf.sub, okf.sort, okf.period
                st:saveSetting("feed", feed); st:flush()
                info((bad and ("Couldn't open r/" .. bad .. ": ") or "") .. tostring(err or "Failed"), 6)
                if view == nil and bad then return showFeed() end
                if view == nil and menu == nil then
                    -- nothing to show at all (offline...): a minimal screen, never a bare KOReader
                    menu = K.menu{ title = "Old Reddit", items = {
                        { text = "Try again", callback = function() if menu then UIManager:close(menu); menu = nil end; showFeed() end },
                    }, on_close = function() menu = nil; on_close() end }
                end
                return
            end
            good_feed = { sub = feed.sub, sort = feed.sort, period = feed.period }
            st:saveSetting("feed", feed); st:flush()
            local title = feedTitle() .. (N.mail and "  ✉" or "")
            if view then view:setListing(title, L, count or 0)
            else
                view = makeFeedView(title, L, count or 0)
            end
        end)
    end
    _G.KT_OR_GOTO = function(sub) feed.sub = sub; feed.foryou = nil; showFeed() end

    -- testing: KTOR_VIDEO=<stream url> opens the video player over the app at start (desktop harness)
    local test_video = os.getenv("KTOR_VIDEO")
    if test_video and test_video ~= "" then UIManager:scheduleIn(2, function() playVideo(test_video, "Test video") end) end
    if imported > 0 then info(imported .. " cookie(s) imported from cookies.txt", 2) end
    if not N.hasCookie() and (os.getenv("KTOR_MOCK") or "") == "" then
        -- still try: if Reddit lets the page through logged-out, fine; otherwise the error explains sign-in
        menu = K.menu{ title = "Old Reddit", items = {
            { text = "Sign in / import cookies…", callback = account },
            { text = "Try without signing in", callback = function() showFeed() end },
        }, left_icon = "appbar.menu", on_left = function() mainMenu() end,
           on_close = function() menu = nil; on_close() end }
    else
        showFeed()
    end
end
