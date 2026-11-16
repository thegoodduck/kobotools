-- kobotools: Old Reddit. A native e-ink client for old.reddit.com, signed in with your own session
-- (cookie imported from the PC, or old.reddit's username/password login). Pages are plain HTML parsed
-- by ktor_html.lua; no JavaScript, no browser.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.oldreddit = function(on_close)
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

    local function showImages(urls)
        if not urls or #urls == 0 then return info("No pictures in this post.", 2) end
        local function open(i)
            load("Loading picture " .. i .. "/" .. #urls .. "…", function() return N.image(urls[i]) end, function(bytes)
                local path = "/tmp/kt-oldreddit-img"
                local f = io.open(path, "wb")
                if not f then return info("Can't write /tmp") end
                f:write(bytes); f:close()
                local ok, err = pcall(function()
                    local iv = require("ui/widget/imageviewer"):new{
                        file = path, fullscreen = true, with_title_bar = true,
                        title_text = (#urls > 1) and ("Picture " .. i .. " of " .. #urls .. "  (close → next)") or "Picture",
                        close_callback = function() if i < #urls then UIManager:nextTick(function() open(i + 1) end) end end,
                    }
                    UIManager:show(iv)
                end)
                if not ok then info("Can't show this picture:\n" .. tostring(err), 5) end
            end)
        end
        open(1)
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
        if p.images and #p.images > 0 then out[#out + 1] = "▣ " .. #p.images .. " picture(s): tap Pictures" end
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
                out[#out + 1] = "\n" .. bar .. "#" .. n .. "  " .. c.author .. (c.op and " (OP)" or "") ..
                    " · " .. (c.score and (c.score .. " pts") or "•") .. " · " .. ago(c.time) .. mark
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
                            { text = "Pictures", enabled = p.images and #p.images > 0, callback = function() showImages(p.images) end },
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
    local menu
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
        return (feed.sub and ("r/" .. feed.sub) or "Front page") .. " · " .. feed.sort
    end
    local function postItem(p)
        local meta = (feed.sub and "" or ("r/" .. (p.sub or "?") .. " · ")) .. ago(p.time) ..
            ((p.domain and not p.is_self and not p.domain:find("reddit")) and (" · " .. p.domain) or "")
        return {
            text = (p.stickied and "▶ " or "") .. (p.nsfw and "[nsfw] " or "") .. p.title .. "  — " .. meta,
            mandatory = num(p.score) .. " · " .. num(p.comments) .. "c",
            callback = function() openThread(p.permalink) end,
            hold_callback = function()
                local dlg
                local function b(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
                dlg = ButtonDialog:new{ title = p.title:sub(1, 80), buttons = {
                    b("▲ Upvote", function() load("Voting…", function() return N.vote(p.name, 1) end, function() info("▲", 1) end) end),
                    b("▼ Downvote", function() load("Voting…", function() return N.vote(p.name, -1) end, function() info("▼", 1) end) end),
                    b("Open link in Lite Web", function() K.web(p.url) end),
                    b("r/" .. (p.sub or "?"), function() feed.sub = p.sub; showFeed() end),
                } }
                UIManager:show(dlg)
            end,
        }
    end
    local function mainMenu()
        local dlg
        local function b(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
        local list = {
            b("Front page", function() feed.sub = nil; showFeed() end),
            b("Go to r/…", function()
                ask("Subreddit", "", function(s)
                    s = s:gsub("^%s*/?r/", ""):gsub("[^%w_]", "")
                    if s ~= "" then feed.sub = s; showFeed() end
                end)
            end),
            b("My subreddits (" .. #subs .. ")", function()
                local items = {}
                local sm
                for _, s in ipairs(subs) do
                    items[#items + 1] = { text = "r/" .. s, callback = function() UIManager:close(sm); feed.sub = s; showFeed() end }
                end
                if #items == 0 then items[1] = { text = "(open the front page once while signed in)" } end
                sm = K.menu{ title = "My subreddits", items = items, per_page = 12 }
            end),
            b("Sort: " .. feed.sort .. " →", function()
                local sd
                local opts = {}
                for _, so in ipairs(SORTS) do
                    opts[#opts + 1] = {{ text = so, callback = function()
                        UIManager:close(sd); feed.sort = so; showFeed()
                    end }}
                end
                for _, per in ipairs({ "day", "week", "month", "year", "all" }) do
                    opts[#opts + 1] = {{ text = "top of the " .. per, callback = function()
                        UIManager:close(sd); feed.sort = "top"; feed.period = per; showFeed()
                    end }}
                end
                sd = ButtonDialog:new{ title = "Sort", buttons = opts }
                UIManager:show(sd)
            end),
            b("Inbox" .. (N.mail and "  ✉ new" or ""), openInbox),
            b("Account: " .. (N.user and ("u/" .. N.user) or "not signed in"), account),
            b("Refresh", function() showFeed() end),
        }
        dlg = ButtonDialog:new{ title = "Old Reddit", buttons = list }
        UIManager:show(dlg)
    end

    function showFeed(after, count)
        st:saveSetting("feed", feed); st:flush()
        load("Loading " .. feedTitle() .. "…", function()
            local html, err = N.page(feedPath(after, count))
            if not html then return nil, err end
            local L = P.listing(html)
            local s = P.subs(html)
            if N.user and #s > 0 then subs = s; st:saveSetting("subs", subs) end
            return L
        end, function(L)
            local items = {}
            for _, p in ipairs(L.posts) do items[#items + 1] = postItem(p) end
            if #items == 0 then items[1] = { text = "(nothing here)" } end
            if L.after then
                local c = (count or 0) + #L.posts
                items[#items + 1] = { text = "Next page ›", callback = function() showFeed(L.after, c) end }
            end
            local title = feedTitle() .. (N.mail and "  ✉" or "")
            if menu then K.refill(menu, title, items)
            else
                menu = K.menu{ title = title, items = items, per_page = 7, multiline = true, max_lines = 4,
                    left_icon = "appbar.menu", on_left = function() mainMenu() end,
                    on_close = function() menu = nil; _G.KT_OR_GOTO = nil; on_close() end }
            end
        end)
    end
    _G.KT_OR_GOTO = function(sub) feed.sub = sub; showFeed() end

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

return WidgetContainer:extend{ name = "kt_oldreddit", is_doc_only = false }
