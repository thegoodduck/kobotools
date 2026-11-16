-- Reddit Client (kt_snoo): a paged, full-colour Reddit reader for the Kobo Clara Colour.
--   * Feed: colour cards (subreddit chip, title, flair, thumbnail, score), Hot/New/Top/Rising tabs,
--     page with the footer arrows or by swiping; ☰ opens subreddits, search, favourites, account.
--   * Post: title, picture/gallery (tap for full screen), text, then threaded comments with colour
--     depth rails; tap a comment header to fold it, tap its text for vote/reply/links.
--   * Works without setup through Reddit's public feeds; sign in with a Reddit "script" app for
--     scores, threaded comments, voting, saving, replies, your front page, subscriptions and inbox.
-- Modules: ktsnoo_api (network + parsing), ktsnoo_text (markdown/HTML), ktsnoo_img (images).
local WidgetContainer = require("ui/widget/container/widgetcontainer")

_G.KT_APPS = rawget(_G, "KT_APPS") or {}

local function openApp(on_close)
    local Blitbuffer = require("ffi/blitbuffer")
    local Device = require("device")
    local Font = require("ui/font")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local UIManager = require("ui/uimanager")
    local logger = require("logger")
    local K = require("ktkit")
    local T = require("ktsnoo_text")
    local A = require("ktsnoo_api")
    local I = require("ktsnoo_img")
    local Screen = Device.screen

    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local function R(v) return math.floor(v * u + 0.5) end
    local HEADER_H, TABS_H, FOOT_H, SIDE = R(100), R(78), R(92), R(28)
    local BLACK, WHITE = K.BLACK, K.WHITE

    -- palette
    local C = {
        orange = K.rgb(0xFF, 0x45, 0x00), lorange = K.rgb(0xFF, 0xE0, 0xD0), down = K.rgb(0x4A, 0x6C, 0xF0),
        paper = WHITE, line = Blitbuffer.COLOR_LIGHT_GRAY, meta = Blitbuffer.COLOR_DARK_GRAY,
        faint = Blitbuffer.COLOR_GRAY_E, link = K.rgb(0x10, 0x50, 0xC0), lblue = K.C.lblue,
        green = K.C.green, red = K.C.red, blue = K.C.blue, purple = K.C.purple, teal = K.C.teal,
    }
    local SUBC = { K.C.red, K.C.blue, K.C.green, K.C.purple, K.C.orange, K.C.teal, K.C.pink, K.C.brown, K.C.navy, K.C.cyan }
    local RAILS = { K.C.blue, K.C.green, K.C.orange, K.C.purple, K.C.teal, K.C.pink, K.C.red, K.C.brown }
    local function subColor(name)
        local h = 0
        for i = 1, #(name or "") do h = (h * 31 + name:lower():byte(i)) % 1000003 end
        return SUBC[h % #SUBC + 1]
    end

    -- ------------------------------------------------------------ state
    local dir = K.dataDir("snoo")
    local st = K.settings("snoo")
    A.init(st, dir)
    I.init(A.http)
    local S = {
        favs = st:readSetting("favs") or { "kobo", "ereader", "books", "worldnews", "science", "todayilearned", "AskHistorians", "Showerthoughts" },
        text_px = st:readSetting("text_px") or 36,
        serif = st:readSetting("serif") ~= false,
        images = st:readSetting("images") ~= false,
        nsfw = st:readSetting("nsfw") or "hide",
        csort = st:readSetting("csort") or "confidence",
        top_t = st:readSetting("top_t") or "week",
        visited = st:readSetting("visited") or {},
    }
    local function saveS()
        for k, v in pairs(S) do st:saveSetting(k, v) end
        st:flush()
    end
    local function markVisited(p)
        if S.visited[p.id] then return end
        S.visited[p.id] = os.time()
        local n, oldest, ok_ = 0, nil, nil
        for id, t in pairs(S.visited) do
            n = n + 1
            if not oldest or t < S.visited[oldest] then oldest = id end
        end
        if n > 400 and oldest then S.visited[oldest] = nil end
        ok_ = pcall(saveS)
    end

    -- ------------------------------------------------------------ text helpers
    local function face(px, kind)
        local name = "cfont"
        if kind == "serif" then name = "NotoSerif-Regular.ttf"
        elseif kind == "italic" then name = S.serif and "NotoSerif-Italic.ttf" or "NotoSans-Italic.ttf"
        elseif kind == "mono" then name = "infont" end
        return Font:getFace(name, K.fs(px))
    end
    local function bodyKind() return S.serif and "serif" or nil end
    local function textbox(text, px, w, o)
        o = o or {}
        return TextBoxWidget:new{
            text = text, face = face(px, o.kind), bold = o.bold, width = math.max(40, w),
            fgcolor = o.fg or BLACK, bgcolor = o.bg or WHITE, line_height = o.lh or 0.32,
            alignment = "left", justified = false,
        }
    end
    -- one line of (colour) text; returns width, height
    local function label(bb, text, px, x, y, color, bold, maxw)
        local tw = K.ColorText:new{ text = text, face = face(px), bold = bold, fgcolor = color or BLACK, max_width = maxw }
        local sz = tw:getSize()
        if bb then tw:paintTo(bb, x, y) end
        tw:free()
        return sz.w, sz.h
    end
    local function labelV(bb, text, px, x, y, h, color, bold, maxw) -- vertically centred in h
        local _, th = label(nil, text, px, 0, 0, color, bold, maxw)
        return label(bb, text, px, x, y + math.floor((h - th) / 2), color, bold, maxw)
    end
    local function chip(bb, text, px, x, y, h, bg, fg)
        local tw, th = label(nil, text, px, 0, 0, fg, true)
        local pad = R(12)
        if bb then
            K.rrect(bb, x, y, tw + 2 * pad, h, bg, math.floor(h / 3))
            label(bb, text, px, x + pad, y + math.floor((h - th) / 2), fg, true)
        end
        return tw + 2 * pad
    end
    local function fgFor(bg) return K.lum(bg) > 170 and BLACK or WHITE end
    local function flairBg(hex)
        if type(hex) == "string" then
            local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
            if r then return K.rgb(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)) end
        end
        return C.lblue
    end

    -- ------------------------------------------------------------ app object
    local App = { stack = {}, history = {} }
    local function showImagesFor(p)
        if not S.images then return false end
        if p.nsfw and S.nsfw ~= "show" and not p._reveal then return false end
        return true
    end

    -- K.work wrapper that understands rate limits: done(res) only on success
    local function net(msg, fn, done, on_wait, on_fail)
        K.work(msg, fn, function(res, err, wait)
            if res then return done(res, err, wait) end
            if wait then
                if on_wait then return on_wait(wait, err) end
                K.info("Reddit asks us to wait " .. math.ceil(wait) .. " s.\n(" .. tostring(err) .. ")", 5)
                return
            end
            if on_fail then return on_fail(err) end
            K.info("Couldn't reach Reddit:\n" .. tostring(err), 6)
        end)
    end

    -- ============================================================ Pager (a paged full-screen view)
    -- o = { title, left = {text, cb}, right = {text, cb}, tabs = fn() -> { {label, selected}, ... },
    --       on_tab(i), on_end() (next past last page), footer_label(fn), on_close }
    local Pager = InputContainer:extend{ name = "kt_snoo_pager", covers_fullscreen = true }
    function Pager:init()
        self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
        self.ges_events = {
            Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
            Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
            Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
        }
        self.key_events = { Close = { { "Back" } } }
        local grp = Device.input and Device.input.group
        if Device:hasKeys() and grp and grp.PgFwd then
            self.key_events.NextPg = { { grp.PgFwd } }
            self.key_events.PrevPg = { { grp.PgBack } }
        end
        self.rows = self.rows or {}
        self.page, self.starts, self.turns = 1, { 1 }, 0
        self.top = HEADER_H + (self.tabs and TABS_H or 0)
        self.avail = H - self.top - FOOT_H
        self.pending = {}
    end
    function Pager:rowH(i)
        local r = self.rows[i]
        if not r.h then
            local ok, h = pcall(r.measure, r, W)
            if not ok then logger.err("kt_snoo measure:", h); h = R(60) end
            r.h = math.max(1, math.floor(h))
        end
        return r.h
    end
    function Pager:pageStart(n)
        while #self.starts < n do
            local s = self.starts[#self.starts]
            if s > #self.rows then return #self.rows + 1 end
            local y, i = 0, s
            while i <= #self.rows do
                local h = self:rowH(i)
                if y + h > self.avail and i > s then break end
                y = y + h
                i = i + 1
            end
            -- keep headers with what follows them
            if i <= #self.rows then
                local j = i
                while j - 1 > s and self.rows[j - 1].keep_next do j = j - 1 end
                i = j
            end
            self.starts[#self.starts + 1] = i
        end
        return self.starts[n]
    end
    function Pager:hasPage(n) return n >= 1 and self:pageStart(n) <= #self.rows end
    function Pager:lastKnown()
        -- total pages if fully measured, else nil
        local last = self.starts[#self.starts]
        if last > #self.rows then return #self.starts - 1 end
    end
    function Pager:range(n)
        local s = self:pageStart(n)
        local e = self:pageStart(n + 1) - 1
        return s, math.min(e, #self.rows)
    end
    local function freeRow(r)
        if r._tw then r._tw:free(); r._tw = nil end
        if r.free then pcall(r.free, r) end
    end
    function Pager:freeOutside(s, e)
        for i, r in ipairs(self.rows) do if i < s or i > e then freeRow(r) end end
    end
    -- replace rows; keep_row: a row object (or index) to keep on screen
    function Pager:setRows(rows, keep_row)
        for _, r in ipairs(self.rows) do freeRow(r) end
        self.rows = rows
        self.starts = { 1 }
        self.page = 1
        if keep_row then
            local idx = type(keep_row) == "number" and keep_row or nil
            if not idx then
                for i, r in ipairs(rows) do
                    if r == keep_row or (keep_row.key and r.key == keep_row.key) then idx = i break end
                end
            end
            if idx then
                local n = 1
                while self:hasPage(n + 1) and self:pageStart(n + 1) <= idx do n = n + 1 end
                self.page = n
            end
        end
        if not self:hasPage(self.page) then self.page = 1 end
        self:pageShown()
    end
    function Pager:pageShown()
        local s, e = self:range(self.page)
        self:freeOutside(s, e)
        -- images on this page first, then the next page's (prefetch)
        local urls, pend = {}, {}
        for i = s, e do
            for _, url in ipairs(self.rows[i].imgs or {}) do
                urls[#urls + 1] = url
                if I.state(url) ~= "ready" and I.state(url) ~= "failed" then pend[url] = true end
            end
        end
        if self:hasPage(self.page + 1) then
            local s2, e2 = self:range(self.page + 1)
            for i = s2, e2 do for _, url in ipairs(self.rows[i].imgs or {}) do urls[#urls + 1] = url end end
            self:freeOutside(s, e) -- measuring the next page built widgets we don't need yet
        end
        self.pending = pend
        if #urls > 0 then I.want(urls) end
    end
    function Pager:imagesArrived()
        for url in pairs(self.pending) do
            local s = I.state(url)
            if s == "ready" or s == "failed" then
                self.pending[url] = nil
                self.img_dirty = true
            end
        end
        if self.img_dirty then
            self.img_dirty = false
            UIManager:setDirty(self, "ui")
        end
    end
    function Pager:refresh(full)
        UIManager:setDirty(self, full and "full" or "ui")
    end
    function Pager:gotoPage(n)
        if n < 1 then return end
        if not self:hasPage(n) then
            if self.on_end and n > self.page then self.on_end(self) end
            return
        end
        self.page = n
        self.turns = self.turns + 1
        self:pageShown()
        self:refresh(self.turns % 8 == 0)
    end
    function Pager:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local ok, err = pcall(function()
            K.fill(bb, x, y, W, H, C.paper)
            -- header band
            K.fill(bb, x, y, W, HEADER_H, C.orange)
            local bs = math.floor(HEADER_H * 0.7)
            local by = y + math.floor((HEADER_H - bs) / 2)
            if self.left then
                K.rrect(bb, x + R(16), by, bs, bs, WHITE, math.floor(bs / 5))
                K.drawText(bb, self.left.text, R(46), x + R(16), by, bs, bs, C.orange, true)
            end
            if self.right then
                K.rrect(bb, x + W - R(16) - bs, by, bs, bs, WHITE, math.floor(bs / 5))
                K.drawText(bb, self.right.text, R(46), x + W - R(16) - bs, by, bs, bs, C.orange, true)
            end
            local tw = W - 2 * (bs + R(40))
            local lw = label(nil, self.title or "", R(46), 0, 0, WHITE, true, tw)
            labelV(bb, self.title or "", R(46), x + math.floor((W - lw) / 2), y, HEADER_H, WHITE, true, tw)
            -- tabs
            if self.tabs then
                local tabs = self.tabs()
                local n = #tabs
                local ty = y + HEADER_H
                K.fill(bb, x, ty, W, TABS_H, C.lorange)
                local tw2 = math.floor((W - 2 * R(12)) / n)
                for i, t in ipairs(tabs) do
                    local tx = x + R(12) + (i - 1) * tw2
                    if t[2] then
                        K.rrect(bb, tx + R(4), ty + R(8), tw2 - R(8), TABS_H - R(16), C.orange, R(14))
                        K.drawText(bb, t[1], R(30), tx, ty, tw2, TABS_H, WHITE, true)
                    else
                        K.drawText(bb, t[1], R(30), tx, ty, tw2, TABS_H, BLACK, true)
                    end
                end
                K.fill(bb, x, ty + TABS_H - R(3), W, R(3), C.orange)
            end
            -- rows
            local s, e = self:range(self.page)
            local yy = y + self.top
            for i = s, e do
                local r = self.rows[i]
                local h = self:rowH(i)
                r._y = yy - y
                local okr, errr = pcall(r.draw, r, bb, x, yy, W, math.min(h, y + self.top + self.avail - yy))
                if not okr then logger.err("kt_snoo draw:", errr) end
                yy = yy + h
            end
            -- footer
            local fy = y + H - FOOT_H
            K.fill(bb, x, fy, W, FOOT_H, C.paper)
            K.fill(bb, x, fy, W, R(3), C.line)
            local zw = math.floor(W * 0.3)
            local prev_ok, next_ok = self.page > 1, self:hasPage(self.page + 1) or (self.more_available and self.more_available())
            K.rrect(bb, x + R(16), fy + R(12), zw - R(24), FOOT_H - R(22), prev_ok and C.lorange or C.faint, R(16))
            K.drawText(bb, "◀  Prev", R(32), x + R(16), fy + R(12), zw - R(24), FOOT_H - R(22), prev_ok and BLACK or C.line, true)
            K.rrect(bb, x + W - zw + R(8), fy + R(12), zw - R(24), FOOT_H - R(22), next_ok and C.orange or C.faint, R(16))
            K.drawText(bb, (self:hasPage(self.page + 1) or not next_ok) and "Next  ▶" or "More  ▶", R(32), x + W - zw + R(8), fy + R(12), zw - R(24), FOOT_H - R(22), next_ok and WHITE or C.line, true)
            local total = self:lastKnown()
            local mid = self.footer_label and self.footer_label(self) or ("Page " .. self.page .. (total and (" of " .. total) or ""))
            K.drawText(bb, mid, R(28), x + zw, fy, W - 2 * zw, FOOT_H, C.meta, false)
        end)
        if not ok then logger.err("kt_snoo paint:", err) end
    end
    function Pager:rowAt(py)
        local s, e = self:range(self.page)
        for i = s, e do
            local r = self.rows[i]
            if r._y and py >= r._y and py < r._y + (r.h or 0) then return r, py - r._y end
        end
    end
    local function safe(fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then
            logger.err("kt_snoo:", err)
            K.info("Error: " .. tostring(err), 5)
        end
    end
    function Pager:onTap(_, ges)
        local px, py = ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y
        if py < HEADER_H then
            if px < HEADER_H * 1.3 and self.left then safe(self.left.cb, self)
            elseif px > W - HEADER_H * 1.3 and self.right then safe(self.right.cb, self)
            elseif self.on_title then safe(self.on_title, self) end
        elseif self.tabs and py < HEADER_H + TABS_H then
            local n = #self.tabs()
            local i = math.floor((px - R(12)) / ((W - 2 * R(12)) / n)) + 1
            if i >= 1 and i <= n and self.on_tab then safe(self.on_tab, self, i) end
        elseif py >= H - FOOT_H then
            if px < W * 0.3 then self:gotoPage(self.page - 1)
            elseif px > W * 0.7 then self:gotoPage(self.page + 1)
            elseif self.on_mid then safe(self.on_mid, self)
            elseif self.page ~= 1 then self:gotoPage(1) end
        else
            local r, ly = self:rowAt(py)
            if r and r.tap then safe(r.tap, r, px, ly, self) end
        end
        return true
    end
    function Pager:onHold(_, ges)
        local px, py = ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y
        if py > self.top and py < H - FOOT_H then
            local r, ly = self:rowAt(py)
            if r and (r.hold or r.tap) then safe(r.hold or r.tap, r, px, ly, self) end
        end
        return true
    end
    function Pager:onSwipe(_, ges)
        local d = ges.direction
        if d == "west" or d == "north" then self:gotoPage(self.page + 1)
        elseif d == "east" or d == "south" then self:gotoPage(self.page - 1) end
        return true
    end
    function Pager:onNextPg() self:gotoPage(self.page + 1) return true end
    function Pager:onPrevPg() self:gotoPage(self.page - 1) return true end
    function Pager:onClose() self:close() return true end
    function Pager:close()
        if self.closed then return end
        self.closed = true
        for _, r in ipairs(self.rows) do freeRow(r) end
        for i = #App.stack, 1, -1 do if App.stack[i] == self then table.remove(App.stack, i) end end
        UIManager:close(self, "full")
        if self.on_close then safe(self.on_close, self) end
    end
    function App.push(view)
        App.stack[#App.stack + 1] = view
        UIManager:show(view, "full")
    end
    I.on_ready = function()
        local top = App.stack[#App.stack]
        if top and top.imagesArrived then top:imagesArrived() end
    end

    -- ============================================================ rows
    local function railsX(depth) return SIDE + math.min(depth, 8) * R(24) + (depth > 0 and R(10) or 0) end
    local function drawRails(bb, x, y, h, depth)
        for i = 1, math.min(depth or 0, 8) do
            K.fill(bb, x + SIDE + (i - 1) * R(24) + R(4), y, R(4), h, RAILS[(i - 1) % #RAILS + 1])
        end
    end

    -- simple message row
    local function msgRow(text, o)
        o = o or {}
        local r = { tap = o.tap, key = o.key }
        function r.measure(row, w)
            row._tw = textbox(text, o.px or R(32), w - 2 * SIDE - R(40), { fg = o.fg or C.meta, bold = o.bold, bg = o.bg })
            return row._tw:getSize().h + R(70)
        end
        function r.draw(row, bb, x, y, w, h)
            if not row._tw then row.measure(row, w) end
            if o.bg then K.rrect(bb, x + SIDE, y + R(14), w - 2 * SIDE, row.h - R(28), o.bg, R(18)) end
            row._tw:paintTo(bb, x + SIDE + R(20), y + R(35))
        end
        return r
    end

    -- paragraph row; o = { depth, style, px, tap, hold, gap }
    local function paraRow(para, o)
        o = o or {}
        local r = { tap = o.tap, hold = o.hold, depth = o.depth or 0, key = o.key }
        local style = para.s
        local px = o.px or S.text_px
        local function geom(w)
            local x0 = railsX(r.depth)
            local tw = w - x0 - SIDE
            if style == "q" then return x0 + R(22), tw - R(22) end
            if style == "code" then return x0 + R(14), tw - R(28) end
            return x0, tw
        end
        local function build(w)
            local _, tw = geom(w)
            if style == "h" then return textbox(para.t, px + 4, tw, { bold = true }) end
            if style == "q" then return textbox(para.t, px - 2, tw, { kind = "italic", fg = C.meta }) end
            if style == "code" then return textbox(para.t, px - 8, tw, { kind = "mono", bg = C.faint, lh = 0.15 }) end
            return textbox(para.t, px, tw, { kind = bodyKind(), lh = 0.36 })
        end
        local gap = o.gap or R(16)
        function r.measure(row, w)
            if style == "hr" then return R(36) end
            row._tw = build(w)
            local h = row._tw:getSize().h + gap
            if style == "code" then h = h + R(20) end
            return h
        end
        function r.draw(row, bb, x, y, w, h)
            drawRails(bb, x, y, h, row.depth)
            if style == "hr" then K.fill(bb, x + railsX(row.depth), y + R(16), w - railsX(row.depth) - SIDE, R(3), C.line) return end
            if not row._tw then row._tw = build(w) end
            local tx = geom(w)
            if style == "q" then K.fill(bb, x + railsX(row.depth), y, R(6), row._tw:getSize().h, C.line) end
            if style == "code" then
                K.fill(bb, x + railsX(row.depth), y, w - railsX(row.depth) - SIDE, row._tw:getSize().h + R(20), C.faint)
                row._tw:paintTo(bb, x + tx, y + R(10))
            else
                row._tw:paintTo(bb, x + tx, y)
            end
        end
        return r
    end
    local function parasOf(item)
        if not item._paras then
            if item.md and item.md ~= "" then item._paras, item._links = T.markdown(item.md)
            elseif item.html and item.html ~= "" then item._paras, item._links = T.html(item.html)
            else item._paras, item._links = {}, {} end
        end
        return item._paras, item._links
    end
    local function addParaRows(rows, item, o)
        local paras = parasOf(item)
        local n = 0
        local function opts()
            n = n + 1
            local oo = {}
            for k, v in pairs(o) do oo[k] = v end
            oo.key = (o.key or "p") .. ":" .. n
            return oo
        end
        for _, p in ipairs(paras) do
            if p.s == "hr" or p.s == "code" then
                rows[#rows + 1] = paraRow(p, opts())
            else
                for _, chunk in ipairs(T.chunks(p.t, 600)) do
                    rows[#rows + 1] = paraRow({ t = chunk, s = p.s }, opts())
                end
            end
        end
    end

    -- row of buttons. specs = { {text=, bg=, fg=, cb=}, ... }
    local function buttonsRow(specs, o)
        o = o or {}
        local r = { h = o.h or R(96), depth = o.depth or 0 }
        function r.measure() return r.h end
        function r.draw(row, bb, x, y, w, h)
            drawRails(bb, x, y, h, row.depth)
            local x0 = x + railsX(row.depth)
            local n = #specs
            local gap = R(12)
            local bw = math.floor((w - railsX(row.depth) - SIDE - gap * (n - 1)) / n)
            for i, sp in ipairs(specs) do
                local bx = x0 + (i - 1) * (bw + gap)
                local bg = sp.bg or C.faint
                K.rrect(bb, bx, y + R(10), bw, h - R(20), bg, R(16))
                K.drawText(bb, sp.text, sp.px or R(30), bx, y + R(10), bw, h - R(20), sp.fg or fgFor(bg), true)
            end
        end
        function r.tap(row, px)
            local n = #specs
            local gap = R(12)
            local x0 = railsX(row.depth)
            local bw = math.floor((W - x0 - SIDE - gap * (n - 1)) / n)
            local i = math.floor((px - x0) / (bw + gap)) + 1
            if i >= 1 and i <= n and specs[i].cb then specs[i].cb() end
        end
        return r
    end

    local function badgesOf(p)
        local b = {}
        if p.sticky then b[#b + 1] = { "Pinned", C.green, WHITE } end
        if p.nsfw then b[#b + 1] = { "NSFW", C.red, WHITE } end
        if p.spoiler then b[#b + 1] = { "Spoiler", BLACK, WHITE } end
        if p.flair then
            local bg = flairBg(p.flair_bg)
            b[#b + 1] = { p.flair, bg, fgFor(bg) }
        end
        if p.gallery then b[#b + 1] = { "Gallery · " .. #p.gallery, C.purple, WHITE }
        elseif p.gallery_link then b[#b + 1] = { "Gallery", C.purple, WHITE } end
        if p.video then b[#b + 1] = { "▶ Video", C.teal, WHITE } end
        if p.xpost then b[#b + 1] = { "↗ from r/" .. p.xpost, C.lblue, BLACK } end
        if p.locked then b[#b + 1] = { "Locked", K.C.brown, WHITE } end
        return b
    end
    local function drawBadges(bb, b, x, y, maxw)
        local cx = x
        for _, bd in ipairs(b) do
            local text = bd[1]
            if #text > 28 then text = text:sub(1, 26):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "…" end
            local cw = chip(nil, text, R(24), 0, 0, R(40), bd[2], bd[3])
            if cx + cw > x + maxw then break end
            chip(bb, text, R(24), cx, y, R(40), bd[2], bd[3])
            cx = cx + cw + R(10)
        end
    end
    -- "r/sub  u/author · 5h · domain" ; returns nothing
    local function drawMeta(bb, p, x, y, maxw, show_sub)
        local cx = x
        if show_sub ~= false and p.sub ~= "" then
            local sc = subColor(p.sub)
            cx = cx + chip(bb, "r/" .. p.sub, R(25), cx, y, R(42), sc, WHITE) + R(12)
        end
        local bits = {}
        if p.author and p.author ~= "" then bits[#bits + 1] = "u/" .. p.author end
        if p.created then bits[#bits + 1] = T.ago(p.created) end
        if p.domain and p.domain ~= "" and not p.is_self then bits[#bits + 1] = p.domain end
        labelV(bb, table.concat(bits, " · "), R(26), cx, y, R(42), C.meta, false, x + maxw - cx)
    end
    local function scoreText(p)
        local arrow = "▲ "
        return arrow .. T.num(p.score)
    end
    local function scoreColor(likes)
        if likes == true then return C.orange elseif likes == false then return C.down end
        return BLACK
    end

    -- ------------------------------------------------------------ feed card
    local THUMB = R(180)
    local function cardRow(p, show_sub)
        local r = { post = p }
        local PAD, META_H, GAP = R(20), R(42), R(10)
        local function hasBox()
            if p.thumb and showImagesFor(p) then return "thumb" end
            if p.nsfw and S.nsfw ~= "show" and (p.thumb or p.image) then return "nsfw" end
            if not p.is_self then return "link" end
        end
        local function titleW(w)
            local cw = w - 2 * SIDE - R(10)
            return hasBox() and (cw - THUMB - R(20)) or cw
        end
        local function build(w)
            local visited = S.visited[p.id] ~= nil
            return textbox(p.title, S.text_px - 4, titleW(w), { bold = true, fg = visited and C.meta or BLACK, lh = 0.2 })
        end
        r.imgs = (hasBox() == "thumb") and { p.thumb } or nil
        function r.measure(row, w)
            row._tw = build(w)
            local hh = META_H + GAP + row._tw:getSize().h
            if #badgesOf(p) > 0 then hh = hh + GAP + R(40) end
            if p.kind == "api" then hh = hh + GAP + R(40) end
            if hasBox() then hh = math.max(hh, META_H + GAP + THUMB) end
            return hh + 2 * PAD
        end
        function r.draw(row, bb, x, y, w, h)
            if not row._tw then row._tw = build(w) end
            local sc = subColor(p.sub)
            K.fill(bb, x, y + R(6), R(10), h - R(12), sc)
            local cx, cy = x + SIDE + R(10), y + PAD
            local cw = w - 2 * SIDE - R(10)
            drawMeta(bb, p, cx, cy, cw, show_sub)
            cy = cy + META_H + GAP
            row._tw:paintTo(bb, cx, cy)
            local ty = cy
            cy = cy + row._tw:getSize().h
            local b = badgesOf(p)
            if #b > 0 then cy = cy + GAP; drawBadges(bb, b, cx, cy, titleW(w)); cy = cy + R(40) end
            if p.kind == "api" then
                cy = cy + GAP
                local sw = labelV(bb, scoreText(p), R(28), cx, cy, R(40), scoreColor(p.likes), true)
                local txt = T.num(p.ncom) .. (p.ncom == 1 and " comment" or " comments")
                labelV(bb, txt, R(28), cx + sw + R(30), cy, R(40), C.meta, false)
                if p.saved then labelV(bb, "★ saved", R(28), cx + titleW(w) - R(130), cy, R(40), K.C.orange, true) end
            end
            -- thumbnail box
            local box = hasBox()
            if box then
                local bx = x + w - SIDE - THUMB
                if box == "thumb" then
                    local img = I.get(p.thumb, THUMB, THUMB, "cover")
                    if img then
                        bb:blitFrom(img, bx, ty, 0, 0, THUMB, THUMB)
                    else
                        K.rrect(bb, bx, ty, THUMB, THUMB, C.faint, R(12))
                        if img == nil then K.drawText(bb, "…", R(40), bx, ty, THUMB, THUMB, C.meta, true)
                        else K.drawText(bb, "↗", R(60), bx, ty, THUMB, THUMB, C.meta, true) end
                    end
                elseif box == "nsfw" then
                    K.rrect(bb, bx, ty, THUMB, THUMB, C.lorange, R(12))
                    K.drawText(bb, "NSFW", R(34), bx, ty, THUMB, THUMB, C.red, true)
                else
                    K.rrect(bb, bx, ty, THUMB, THUMB, C.lblue, R(12))
                    K.drawText(bb, "↗", R(64), bx, ty, THUMB, math.floor(THUMB * 0.7), C.link, true)
                    local d = (p.domain or ""):gsub("^www%.", "")
                    K.drawText(bb, #d > 16 and (d:sub(1, 15) .. "…") or d, R(22), bx, ty + math.floor(THUMB * 0.55), THUMB, math.floor(THUMB * 0.4), C.link, false)
                end
            end
            K.fill(bb, x + SIDE, y + h - R(2), w - 2 * SIDE, R(2), C.line)
        end
        function r.tap(row, px, ly)
            local box = hasBox()
            if box == "thumb" and px > W - SIDE - THUMB and (p.image or p.gallery) then return App.openImages(p) end
            App.openPost(p)
        end
        function r.hold() App.postActions(p) end
        return r
    end

    -- ============================================================ image viewer
    function App.openImages(p, start)
        local list = p.gallery or (p.image and { p.image }) or (p.thumb and { { url = p.thumb } }) or nil
        if not list then return K.info("No picture in this post.") end
        local idx = start or 1
        local v
        local IW, IH = W - 2 * R(16), H - HEADER_H - FOOT_H - R(24)
        local row = { h = IH + R(24) }
        function row.measure() return row.h end
        function row.draw(_, bb, x, y)
            local it = list[idx]
            local img = I.get(it.url, IW, IH - (it.caption and R(60) or 0), "fit")
            if img then
                local ih = IH - (it.caption and R(60) or 0)
                bb:blitFrom(img, x + math.floor((W - img:getWidth()) / 2), y + R(12) + math.floor((ih - img:getHeight()) / 2), 0, 0, img:getWidth(), img:getHeight())
            else
                K.drawText(bb, img == nil and "Loading picture…" or "Couldn't load this picture", R(36), x, y, W, IH, C.meta, false)
            end
            if it.caption then K.drawText(bb, it.caption, R(28), x + SIDE, y + IH - R(50), W - 2 * SIDE, R(60), C.meta, false) end
        end
        function row.tap(_, px)
            if px < W / 3 then v:gotoPage(v.page - 1) elseif px > W * 2 / 3 then v:gotoPage(v.page + 1) end
        end
        -- one "page" per picture: rows are identical size, each row draws list[idx]
        local rows = {}
        for i = 1, #list do
            local rr = setmetatable({ i = i, imgs = { list[i].url } }, { __index = row })
            rr.draw = function(self_, bb, x, y, w, h) idx = self_.i; row.draw(self_, bb, x, y, w, h) end
            rows[i] = rr
        end
        v = Pager:new{
            title = #list > 1 and (p.title ~= "" and p.title or "Gallery") or (p.title ~= "" and p.title or "Picture"),
            right = { text = "✕", cb = function(self_) self_:close() end },
            left = { text = "↗", cb = function() K.web(list[idx].url) end },
            rows = rows,
            footer_label = function(self_) return #list > 1 and (self_.page .. " / " .. #list) or "Tap ↗ to open in Lite Web" end,
        }
        v.top = HEADER_H
        App.push(v)
        v:setRows(rows, start or 1)
        v:refresh(true)
    end

    -- ============================================================ actions
    local function needSignIn()
        if A.signedIn() then return false end
        K.confirm("Voting, saving and replying need you to sign in with a Reddit app.\n\nSet it up now?", function() App.signIn() end, "Sign in")
        return true
    end
    local function applyVote(item, want, after)
        if needSignIn() then return end
        local old = item.likes == true and 1 or (item.likes == false and -1 or 0)
        local new = (old == want) and 0 or want
        net(new == 0 and "Removing vote…" or "Voting…", function() return A.vote(item.name, new) end, function()
            item.score = (item.score or 0) + (new - old)
            if new == 1 then item.likes = true elseif new == -1 then item.likes = false else item.likes = nil end
            if after then after() end
        end)
    end
    local function applySave(item, after)
        if needSignIn() then return end
        local on = not item.saved
        net(on and "Saving…" or "Unsaving…", function() return A.setSaved(item.name, on) end, function()
            item.saved = on
            if after then after() end
        end)
    end
    local function showLinks(links)
        if not links or #links == 0 then return K.info("No links here.") end
        local opts = {}
        for i, l in ipairs(links) do
            local t = l[1] ~= l[2] and (l[1] .. "\n" .. l[2]) or l[2]
            opts[i] = #t > 120 and (t:sub(1, 118) .. "…") or t
        end
        K.choose("Open link", opts, function(i)
            local url = links[i][2]
            if url:find("^/r/") or url:find("^/u/") then url = "https://www.reddit.com" .. url end
            local sub = url:match("^https?://[%w%.]*reddit%.com/r/([%w_]+)/?$") or url:match("^/?r/([%w_]+)/?$")
            if sub then return App.openSub(sub) end
            K.web(url)
        end)
    end
    local function compose(title, cb)
        local InputDialog = require("ui/widget/inputdialog")
        local dlg
        dlg = InputDialog:new{
            title = title, input = "", allow_newline = true, fullscreen = true,
            input_hint = "Write your comment (Reddit markdown)",
            buttons = { {
                { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                { text = "Send", callback = function()
                    local t = dlg:getInputText()
                    if t:gsub("%s", "") == "" then return end
                    UIManager:close(dlg)
                    safe(cb, t)
                end },
            } },
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    function App.postActions(p, view)
        local function redraw()
            if view and view.V then return view.V.rebuild() end
            local top = App.stack[#App.stack]
            if top then
                for _, r in ipairs(top.rows) do if r.post == p then freeRow(r) end end
                top:refresh()
            end
        end
        local opts, fns = {}, {}
        local function add(t, f) opts[#opts + 1] = t; fns[#fns + 1] = f end
        if A.signedIn() then
            add(p.likes == true and "▲ Remove upvote" or "▲ Upvote", function() applyVote(p, 1, redraw) end)
            add(p.likes == false and "▼ Remove downvote" or "▼ Downvote", function() applyVote(p, -1, redraw) end)
            add(p.saved and "☆ Unsave" or "★ Save", function() applySave(p, redraw) end)
        end
        if not view then add("Open post", function() App.openPost(p) end) end
        if not p.is_self and p.url ~= "" then add("↗ Open link in Lite Web", function() K.web(p.url) end) end
        add("Open on reddit.com (Lite Web)", function() K.web((p.permalink or ""):gsub("://www%.", "://old.")) end)
        if p.sub ~= "" then add("Go to r/" .. p.sub, function() if view then view:close() end App.openSub(p.sub) end) end
        if p.author ~= "" and p.author ~= "[deleted]" then add("Posts by u/" .. p.author, function() if view then view:close() end App.openUser(p.author) end) end
        local favd = false
        for _, f in ipairs(S.favs) do if f:lower() == p.sub:lower() then favd = true end end
        if p.sub ~= "" and not favd then add("☆ Add r/" .. p.sub .. " to favourites", function() table.insert(S.favs, p.sub); saveS(); K.info("Added r/" .. p.sub .. " to favourites.", 2) end) end
        K.choose(p.title ~= "" and (#p.title > 80 and p.title:sub(1, 78) .. "…" or p.title) or "Post", opts, function(i) fns[i]() end)
    end

    -- ============================================================ post view
    local SORTS = { { "confidence", "Best" }, { "top", "Top" }, { "new", "New" }, { "controversial", "Controversial" }, { "old", "Old" }, { "qa", "Q&A" } }
    local function sortName(s) for _, x in ipairs(SORTS) do if x[1] == s then return x[2] end end return s end

    function App.openPost(p)
        markVisited(p)
        local top = App.stack[#App.stack]
        if top then for _, r in ipairs(top.rows) do if r.post == p then freeRow(r) end end end
        local V = { post = p, comments = nil, cstate = "loading", sort = S.csort }
        local view
        view = Pager:new{
            title = p.sub ~= "" and ("r/" .. p.sub) or "Post",
            left = { text = "‹", cb = function(self_) self_:close() end },
            right = { text = "⋯", cb = function() App.postActions(V.post, view) end },
            on_title = function() if V.post.sub ~= "" then view:close(); App.openSub(V.post.sub) end end,
        }

        local function countHidden(list, i)
            local d, n = list[i].depth, 0
            for j = i + 1, #list do
                if list[j].depth <= d then break end
                if list[j].kind == "c" then n = n + 1 end
            end
            return n
        end

        local build -- forward
        local function commentRows(rows)
            local list = V.comments or {}
            local i = 1
            while i <= #list do
                local c = list[i]
                local d = c.depth or 0
                if c.kind == "c" then
                    -- header
                    local ckey = "c:" .. tostring(c.id or c)
                    local head = { depth = d, keep_next = true, c = c, h = R(d == 0 and 72 or 60), key = ckey }
                    function head.measure() return head.h end
                    function head.draw(row, bb, x, y, w, h)
                        drawRails(bb, x, y, h, d)
                        local top_pad = 0
                        if d == 0 then K.fill(bb, x + SIDE, y + R(4), w - 2 * SIDE, R(2), C.line); top_pad = R(12) end
                        local cx = x + railsX(d)
                        local hy = y + top_pad
                        local hh = h - top_pad
                        local ac = BLACK
                        if c.op then ac = C.blue elseif c.mod then ac = C.green end
                        if A.cfg.username ~= "" and c.author == A.cfg.username then ac = C.orange end
                        local aw = labelV(bb, c.author, R(28), cx, hy, hh, ac, true, math.floor(w * 0.45))
                        cx = cx + aw + R(10)
                        if c.op then cx = cx + chip(bb, "OP", R(22), cx, hy + math.floor((hh - R(36)) / 2), R(36), C.blue, WHITE) + R(8) end
                        if c.mod then cx = cx + chip(bb, "MOD", R(22), cx, hy + math.floor((hh - R(36)) / 2), R(36), C.green, WHITE) + R(8) end
                        if c.sticky then cx = cx + chip(bb, "Pinned", R(22), cx, hy + math.floor((hh - R(36)) / 2), R(36), C.green, WHITE) + R(8) end
                        local bits = {}
                        if c.score and A.isApi() then bits[#bits + 1] = c.hidden_score and "▲ ?" or ("▲ " .. T.num(c.score)) end
                        if c.created then bits[#bits + 1] = T.ago(c.created) end
                        if c.saved then bits[#bits + 1] = "★" end
                        if c._hidden then bits[#bits + 1] = c._hidden .. " hidden" end
                        local meta = table.concat(bits, " · ")
                        local mcol = (c.likes == true and C.orange) or (c.likes == false and C.down) or C.meta
                        labelV(bb, meta, R(26), cx + R(6), hy, hh, mcol, c.likes ~= nil, x + w - SIDE - R(70) - cx)
                        K.drawText(bb, c._fold and "[+]" or "[–]", R(26), x + w - SIDE - R(64), hy, R(64), hh, C.meta, true)
                    end
                    local ci = i
                    function head.tap()
                        c._fold = not c._fold
                        c._hidden = c._fold and countHidden(list, ci) or nil
                        build(head)
                    end
                    function head.hold() App.commentActions(V, c) end
                    rows[#rows + 1] = head
                    if c._fold then
                        -- skip the folded subtree
                        local j = i + 1
                        while j <= #list and (list[j].depth or 0) > d do j = j + 1 end
                        i = j
                        rows[#rows + 1] = { h = R(14), depth = d, key = ckey .. ":end", measure = function() return R(14) end, draw = function(_, bb, x, y, w, h) drawRails(bb, x, y, h, d) end }
                    else
                        local tap = function() App.commentActions(V, c) end
                        local n0 = #rows
                        addParaRows(rows, c, { depth = d, tap = tap, gap = R(10), key = ckey })
                        if #rows == n0 then rows[#rows + 1] = paraRow({ t = "[deleted]", s = "q" }, { depth = d, tap = tap, key = ckey .. ":del" }) end
                        rows[#rows + 1] = { h = R(14), depth = d, key = ckey .. ":end", measure = function() return R(14) end, draw = function(_, bb, x, y, w, h) drawRails(bb, x, y, h, d) end, tap = tap }
                        i = i + 1
                    end
                elseif c.kind == "more" then
                    local mr = { depth = d, h = R(70), key = "m:" .. tostring(c.id or c) }
                    function mr.measure() return mr.h end
                    function mr.draw(_, bb, x, y, w, h)
                        drawRails(bb, x, y, h, d)
                        local n = c.count > 0 and c.count or #c.children
                        labelV(bb, "⊕  " .. n .. (n == 1 and " more reply" or " more replies"), R(28), x + railsX(d), y, h, C.link, true)
                    end
                    function mr.tap() App.loadMore(V, c, mr) end
                    rows[#rows + 1] = mr
                    i = i + 1
                else -- continue thread
                    local cr = { depth = d, h = R(70), key = "k:" .. tostring(c.parent or c) }
                    function cr.measure() return cr.h end
                    function cr.draw(_, bb, x, y, w, h)
                        drawRails(bb, x, y, h, d)
                        labelV(bb, "Continue this thread ↗", R(28), x + railsX(d), y, h, C.link, true)
                    end
                    function cr.tap()
                        local pid = (c.parent or ""):gsub("^t1_", "")
                        K.web((V.post.permalink:gsub("://www%.", "://old.")) .. pid .. "/")
                    end
                    rows[#rows + 1] = cr
                    i = i + 1
                end
            end
        end

        build = function(keep)
            local p_ = V.post
            local rows = {}
            -- head: meta, title, badges, score
            local headr = { post = p_, key = "head" }
            local function titleTw(w) return textbox(p_.title, S.text_px + 10, w - 2 * SIDE, { bold = true, lh = 0.2 }) end
            function headr.measure(row, w)
                row._tw = titleTw(w)
                local hh = R(24) + R(42) + R(14) + row._tw:getSize().h
                if #badgesOf(p_) > 0 then hh = hh + R(14) + R(40) end
                if p_.kind == "api" then hh = hh + R(14) + R(40) end
                return hh + R(20)
            end
            function headr.draw(row, bb, x, y, w)
                if not row._tw then row._tw = titleTw(w) end
                local cy = y + R(24)
                drawMeta(bb, p_, x + SIDE, cy, w - 2 * SIDE, true)
                cy = cy + R(42) + R(14)
                row._tw:paintTo(bb, x + SIDE, cy)
                cy = cy + row._tw:getSize().h
                local b = badgesOf(p_)
                if #b > 0 then cy = cy + R(14); drawBadges(bb, b, x + SIDE, cy, w - 2 * SIDE); cy = cy + R(40) end
                if p_.kind == "api" then
                    cy = cy + R(14)
                    local sw = labelV(bb, scoreText(p_), R(28), x + SIDE, cy, R(40), scoreColor(p_.likes), true)
                    local extra = T.num(p_.ncom) .. " comments"
                    if p_.ratio then extra = extra .. " · " .. math.floor(p_.ratio * 100 + 0.5) .. "% upvoted" end
                    labelV(bb, extra, R(28), x + SIDE + sw + R(24), cy, R(40), C.meta, false)
                end
            end
            function headr.tap() App.postActions(p_, view) end
            rows[#rows + 1] = headr

            -- media
            local media_url = p_.image and p_.image.url or ((p_.video or p_.gallery_link) and p_.thumb) or nil
            if media_url and (S.images or p_._reveal) then
                local mr = { post = p_, key = "media" }
                local box_w = W - 2 * SIDE
                local mh
                if p_.image and p_.image.w and p_.image.h and p_.image.w > 0 then
                    mh = math.min(math.floor(box_w * p_.image.h / p_.image.w), math.floor(view.avail * 0.62))
                else
                    mh = math.floor(view.avail * 0.5)
                end
                mh = math.max(mh, R(200))
                mr.h = mh + R(24)
                local hidden = p_.nsfw and S.nsfw ~= "show" and not p_._reveal
                if not hidden then mr.imgs = { media_url } end
                function mr.measure() return mr.h end
                function mr.draw(_, bb, x, y)
                    local bx, by = x + SIDE, y + R(8)
                    if hidden then
                        K.rrect(bb, bx, by, box_w, mh, C.lorange, R(16))
                        K.drawText(bb, "NSFW picture — tap to show", R(34), bx, by, box_w, mh, C.red, true)
                        return
                    end
                    local img = I.get(media_url, box_w, mh, "fit")
                    if img then
                        bb:blitFrom(img, bx + math.floor((box_w - img:getWidth()) / 2), by + math.floor((mh - img:getHeight()) / 2), 0, 0, img:getWidth(), img:getHeight())
                    else
                        K.rrect(bb, bx, by, box_w, mh, C.faint, R(16))
                        K.drawText(bb, img == nil and "Loading picture…" or "Picture unavailable", R(32), bx, by, box_w, mh, C.meta, false)
                    end
                    local tag
                    if p_.gallery then tag = "1 / " .. #p_.gallery .. "  ▶ tap for gallery"
                    elseif p_.video then tag = "▶ Video — tap to open in Lite Web"
                    elseif p_.gallery_link then tag = "Gallery — tap to open in Lite Web" end
                    if tag then
                        local cw = chip(nil, tag, R(26), 0, 0, R(48), BLACK, WHITE)
                        chip(bb, tag, R(26), bx + box_w - cw - R(12), by + mh - R(60), R(48), BLACK, WHITE)
                    end
                end
                function mr.tap()
                    if hidden then p_._reveal = true; return build(mr) end
                    if p_.video or (p_.gallery_link and not p_.gallery) then return K.web((p_.permalink or p_.url):gsub("://www%.", "://old.")) end
                    App.openImages(p_)
                end
                rows[#rows + 1] = mr
            end
            -- external link box
            if not p_.is_self and p_.url ~= "" and not (p_.image and p_.url == p_.image.url) and not p_.gallery and not p_.video and not p_.gallery_link and not p_.is_image then
                local lr = { h = R(130), key = "link" }
                function lr.measure() return lr.h end
                function lr.draw(_, bb, x, y, w)
                    local bx, by, bw, bh = x + SIDE, y + R(12), w - 2 * SIDE, R(106)
                    K.rrect(bb, bx, by, bw, bh, C.lblue, R(18))
                    K.drawText(bb, "↗", R(56), bx, by, R(90), bh, C.link, true)
                    labelV(bb, p_.domain ~= "" and p_.domain or "Link", R(30), bx + R(90), by + R(6), R(48), C.link, true, bw - R(110))
                    labelV(bb, p_.url, R(22), bx + R(90), by + R(52), R(40), C.meta, false, bw - R(110))
                end
                function lr.tap() K.web(p_.url) end
                rows[#rows + 1] = lr
            end
            -- body
            local _, plinks = parasOf(p_)
            addParaRows(rows, p_, { tap = function() App.postActions(p_, view) end, key = "body" })
            -- post buttons
            local specs = {}
            if A.signedIn() then
                specs[#specs + 1] = { text = (p_.likes == true and "▲ " or "△ ") .. T.num(p_.score), bg = p_.likes == true and C.orange or C.lorange,
                    cb = function() applyVote(p_, 1, V.rebuild) end }
                specs[#specs + 1] = { text = "▼", bg = p_.likes == false and C.down or C.faint, cb = function() applyVote(p_, -1, V.rebuild) end }
                specs[#specs + 1] = { text = p_.saved and "★ Saved" or "☆ Save", bg = p_.saved and K.C.yellow or C.faint, fg = BLACK, cb = function() applySave(p_, V.rebuild) end }
                specs[#specs + 1] = { text = "✎ Reply", bg = C.lblue, fg = BLACK, cb = function()
                    if p_.locked then return K.info("This post is locked.") end
                    compose("Comment on: " .. p_.title, function(text)
                        net("Sending…", function() return A.reply(p_.name, text) end, function(nc)
                            nc.depth, nc.op = 0, (nc.author == p_.author)
                            V.comments = V.comments or {}
                            table.insert(V.comments, 1, nc)
                            p_.ncom = (p_.ncom or 0) + 1
                            build({ key = "c:" .. tostring(nc.id) })
                            K.info("Comment posted.", 2)
                        end)
                    end)
                end }
            else
                specs[#specs + 1] = { text = "↗ Open on web", bg = C.lblue, fg = BLACK, cb = function() K.web((p_.permalink or ""):gsub("://www%.", "://old.")) end }
            end
            if plinks and #plinks > 0 then specs[#specs + 1] = { text = "Links " .. #plinks, bg = C.faint, fg = BLACK, cb = function() showLinks(plinks) end } end
            local br = buttonsRow(specs)
            br.key = "buttons"
            rows[#rows + 1] = br
            -- comments header
            local ncom = V.comments and #V.comments or 0
            local chead = { h = R(84), keep_next = true, key = "chead" }
            function chead.measure() return chead.h end
            function chead.draw(_, bb, x, y, w, h)
                K.fill(bb, x, y + R(10), w, h - R(20), C.lorange)
                local label_ = "Comments"
                if V.cstate == "ok" then
                    local n = 0
                    for _, c in ipairs(V.comments) do if c.kind == "c" then n = n + 1 end end
                    label_ = (p_.ncom and p_.ncom > 0 and (T.num(p_.ncom) .. " comments")) or (n .. " comments")
                end
                labelV(bb, label_, R(32), x + SIDE, y + R(10), h - R(20), BLACK, true)
                if A.isApi() then
                    local t = "Sort: " .. sortName(V.sort) .. " ▾"
                    local tw = label(nil, t, R(28), 0, 0, C.link, true)
                    labelV(bb, t, R(28), x + w - SIDE - tw, y + R(10), h - R(20), C.link, true)
                end
            end
            function chead.tap(_, px)
                if not A.isApi() or px < W / 2 then return end
                local names = {}
                for i, s in ipairs(SORTS) do names[i] = s[2] end
                K.choose("Sort comments", names, function(i)
                    V.sort = SORTS[i][1]
                    S.csort = V.sort; saveS()
                    V.load(true)
                end)
            end
            rows[#rows + 1] = chead
            if V.cstate == "ok" then
                if ncom == 0 then rows[#rows + 1] = msgRow("No comments yet.") end
                commentRows(rows)
                rows[#rows + 1] = msgRow("— end of comments —", { px = R(26) })
            elseif V.cstate == "loading" then
                rows[#rows + 1] = msgRow("Loading comments…")
            elseif V.cstate == "wait" then
                rows[#rows + 1] = msgRow("Reddit allows about one feed read a minute without signing in. Comments will load by themselves in about " .. math.ceil(V.wait or 60) .. " s — read on meanwhile.\n\nSign in (☰ → Account) for instant, threaded comments.", { bg = C.lorange, fg = BLACK })
            else
                rows[#rows + 1] = msgRow("Couldn't load comments: " .. tostring(V.err) .. "\nTap here to try again.", { bg = C.lorange, fg = BLACK, tap = function() V.load(true) end })
            end
            view:setRows(rows, keep)
            view:refresh()
        end
        V.build = build
        function V.rebuild()
            if view.closed then return end
            build(view.rows[view:pageStart(view.page)])
        end
        view.V = V

        function V.load(force)
            V.token = {}
            local token = V.token
            local function attempt()
                if view.closed or V.token ~= token then return end
                net("Loading comments…", function() return A.comments(V.post, V.sort, force) end, function(post, list)
                    if view.closed then return end
                    if post ~= V.post then
                        for k, v in pairs(post) do if k:sub(1, 1) ~= "_" then V.post[k] = v end end
                        V.post._paras = nil
                    end
                    V.comments, V.cstate = list or {}, "ok"
                    local keep = view.rows[view:pageStart(view.page)]
                    -- keep the reader's place unless they're still on page 1
                    build(view.page > 1 and keep or nil)
                end, function(wait)
                    if view.closed then return end
                    V.cstate, V.wait = "wait", wait
                    local keep = view.rows[view:pageStart(view.page)]
                    build(view.page > 1 and keep or nil)
                    UIManager:scheduleIn(wait, attempt)
                end, function(err)
                    if view.closed then return end
                    V.cstate, V.err = "error", err
                    local keep = view.rows[view:pageStart(view.page)]
                    build(view.page > 1 and keep or nil)
                end)
            end
            attempt()
        end

        App.push(view)
        V.cstate = "loading"
        build()
        UIManager:nextTick(function() V.load(false) end)
    end

    function App.loadMore(V, more, row)
        if not A.isApi() then return end
        net("Loading replies…", function() return A.moreChildren(V.post, more, V.sort) end, function(rows)
            for i, c in ipairs(V.comments) do
                if c == more then
                    table.remove(V.comments, i)
                    for j, nr in ipairs(rows) do
                        nr.op = nr.author == V.post.author
                        table.insert(V.comments, i + j - 1, nr)
                    end
                    break
                end
            end
            V.build(rows[1] and { key = "c:" .. tostring(rows[1].id) } or row)
        end)
    end

    function App.commentActions(V, c)
        local _, links = parasOf(c)
        local opts, fns = {}, {}
        local function add(t, f) opts[#opts + 1] = t; fns[#fns + 1] = f end
        local keepBuild = V.rebuild
        local redo = V.rebuild
        if A.signedIn() and c.name then
            add(c.likes == true and "▲ Remove upvote" or "▲ Upvote", function() applyVote(c, 1, redo) end)
            add(c.likes == false and "▼ Remove downvote" or "▼ Downvote", function() applyVote(c, -1, redo) end)
            add("✎ Reply", function()
                compose("Reply to u/" .. c.author, function(text)
                    net("Sending…", function() return A.reply(c.name, text) end, function(nc)
                        nc.depth, nc.op = (c.depth or 0) + 1, (nc.author == V.post.author)
                        for i, x in ipairs(V.comments) do
                            if x == c then table.insert(V.comments, i + 1, nc) break end
                        end
                        V.build({ key = "c:" .. tostring(nc.id) })
                        K.info("Reply posted.", 2)
                    end)
                end)
            end)
            add(c.saved and "☆ Unsave" or "★ Save", function() applySave(c, redo) end)
        elseif not A.signedIn() then
            add("Sign in to vote and reply…", function() App.signIn() end)
        end
        if links and #links > 0 then add("Links (" .. #links .. ")…", function() showLinks(links) end) end
        add(c._fold and "Unfold thread" or "Fold thread", function()
            c._fold = not c._fold
            if c._fold then
                local n = 0
                for i, x in ipairs(V.comments) do
                    if x == c then
                        for j = i + 1, #V.comments do
                            if V.comments[j].depth <= c.depth then break end
                            if V.comments[j].kind == "c" then n = n + 1 end
                        end
                    end
                end
                c._hidden = n
            else c._hidden = nil end
            keepBuild()
        end)
        if c.author ~= "[deleted]" then add("Posts by u/" .. c.author, function()
            local top = App.stack[#App.stack]
            if top then top:close() end
            App.openUser(c.author)
        end) end
        K.choose("u/" .. c.author, opts, function(i) fns[i]() end)
    end

    -- ============================================================ feed (the root view)
    local DEFAULT_SORTS = { { "hot", "Hot" }, { "new", "New" }, { "top", "Top" }, { "rising", "Rising" } }
    local SEARCH_SORTS = { { "hot", "Best match" }, { "new", "New" }, { "top", "Top" }, { "comments", "Most talk" } }
    local USER_SORTS = { { "new", "New" }, { "hot", "Hot" }, { "top", "Top" } }
    local TOPS = { { "hour", "Hour" }, { "day", "Today" }, { "week", "Week" }, { "month", "Month" }, { "year", "Year" }, { "all", "All time" } }
    local F = { posts = {}, after = nil }
    local feedView

    local function sortsFor(feed)
        if feed.q then return SEARCH_SORTS end
        if feed.user then return USER_SORTS end
        return DEFAULT_SORTS
    end
    local function homeFeed()
        if A.signedIn() then return { path = "", title = "Home", sort = "hot", home = true } end
        if #S.favs > 0 then
            return { path = "/r/" .. table.concat(S.favs, "+"), title = "Home", sort = "hot", home = true }
        end
        return { path = "/r/popular", title = "Popular", sort = "hot" }
    end

    local function feedRows()
        local rows = {}
        local show_sub = not (F.feed.path or ""):find("^/r/[%w_]+$") or F.feed.q ~= nil
        for _, p in ipairs(F.posts) do
            if not (p.nsfw and S.nsfw == "hide_all") then rows[#rows + 1] = cardRow(p, show_sub) end
        end
        if #rows == 0 then
            rows[#rows + 1] = msgRow(F.state == "wait"
                and ("Reddit allows about one feed read a minute without signing in. Loading in about " .. math.ceil(F.wait or 60) .. " s…\n\nTip: sign in (☰ → Account) for fast browsing.")
                or (F.state == "loading" and "Loading…" or (F.state == "error" and ("Couldn't load: " .. tostring(F.err) .. "\nTap to try again.") or "Nothing here.")),
                { bg = C.lorange, fg = BLACK, tap = function() App.load(F.feed, { force = true }) end })
        elseif F.after then
            rows[#rows + 1] = msgRow("▼  Load more posts", { px = R(32), bold = true, fg = C.link, tap = function() App.load(F.feed, { more = true }) end })
        else
            rows[#rows + 1] = msgRow("— that's all —", { px = R(26) })
        end
        return rows
    end
    local function feedTitle(feed)
        local t = feed.title or "Reddit"
        if feed.sort == "top" and not feed.user then
            for _, x in ipairs(TOPS) do if x[1] == (feed.t or S.top_t) then t = t end end
        end
        return t
    end

    function App.load(feed, opts)
        opts = opts or {}
        local token = {}
        F.token = token
        local more = opts.more and F.after
        if not more then
            F.feed = feed
            st:saveSetting("last_feed", feed); st:flush()
        end
        if feedView then feedView.title = feedTitle(F.feed) end
        local function attempt()
            if F.token ~= token or not feedView or feedView.closed then return end
            net(more and "Loading more…" or ("Loading " .. (feed.title or "Reddit") .. "…"), function()
                return A.listing(feed, more and F.after or nil, opts.force)
            end, function(res)
                if F.token ~= token or feedView.closed then return end
                local keep_n
                if more then
                    keep_n = #F.posts + 1
                    for _, p in ipairs(res.posts) do F.posts[#F.posts + 1] = p end
                else
                    F.posts = res.posts
                end
                F.after, F.state = res.after, "ok"
                feedView:setRows(feedRows(), keep_n)
                feedView:refresh(not more)
            end, function(wait)
                if F.token ~= token or feedView.closed then return end
                F.state, F.wait = "wait", wait
                if not more then F.posts = {}; feedView:setRows(feedRows()); feedView:refresh() end
                K.info("Reddit allows about one feed read a minute without signing in.\nLoading in " .. math.ceil(wait) .. " s…", math.min(5, wait))
                UIManager:scheduleIn(wait, attempt)
            end, function(err)
                if F.token ~= token or feedView.closed then return end
                F.state, F.err = "error", err
                if not more then F.posts = {}; feedView:setRows(feedRows()); feedView:refresh() end
                K.info("Couldn't load " .. (feed.title or "Reddit") .. ":\n" .. tostring(err), 6)
            end)
        end
        if not more then
            F.state = "loading"
            F.posts = {}
            feedView:setRows(feedRows())
            feedView:refresh()
            UIManager:nextTick(attempt)
        else
            attempt()
        end
    end
    local function go(feed)
        if F.feed then
            App.history[#App.history + 1] = F.feed
            if #App.history > 20 then table.remove(App.history, 1) end
        end
        -- close anything stacked over the feed
        for i = #App.stack, 2, -1 do App.stack[i]:close() end
        App.load(feed)
    end
    function App.openSub(name)
        name = tostring(name):gsub("^%s*/?r/", ""):gsub("[/%s]", "")
        if name == "" then return end
        go({ path = "/r/" .. name, title = "r/" .. name, sort = "hot", sub = name })
    end
    function App.openUser(name)
        go({ path = "/user/" .. name .. "/submitted", title = "u/" .. name, sort = "new", user = true })
    end

    -- ------------------------------------------------------------ menus
    local function isFav(name)
        for i, f in ipairs(S.favs) do if f:lower() == name:lower() then return i end end
    end
    local function subList(title, subs)
        local items = {}
        local m
        for _, s in ipairs(subs) do
            items[#items + 1] = {
                text = "r/" .. s.name .. (isFav(s.name) and "  ★" or "") .. (s.title and s.title ~= "" and ("\n" .. s.title) or ""),
                mandatory = s.subs and T.num(s.subs) or nil,
                callback = function() UIManager:close(m); App.openSub(s.name) end,
                hold_callback = function()
                    local i = isFav(s.name)
                    if i then table.remove(S.favs, i); K.info("Removed r/" .. s.name .. " from favourites.", 2)
                    else table.insert(S.favs, s.name); K.info("Added r/" .. s.name .. " to favourites.", 2) end
                    saveS()
                end,
            }
        end
        if #items == 0 then items[1] = { text = "Nothing found." } end
        m = K.menu{ title = title .. " (hold = ★ favourite)", items = items, multiline = true, max_lines = 2 }
    end
    local function settingsMenu()
        local m
        local function items()
            local sizes = { { 32, "Small" }, { 36, "Medium" }, { 40, "Large" }, { 46, "Extra large" } }
            local sname = "Medium"
            for _, s in ipairs(sizes) do if s[1] == S.text_px then sname = s[2] end end
            local nsfwn = { show = "show", hide = "hide pictures", hide_all = "hide posts" }
            return {
                { text = "Text size", mandatory = sname, callback = function()
                    local n = {} for i, s in ipairs(sizes) do n[i] = s[2] end
                    K.choose("Text size", n, function(i) S.text_px = sizes[i][1]; saveS(); K.refill(m, "Settings", items()) end)
                end },
                { text = "Reading font", mandatory = S.serif and "Serif" or "Sans", callback = function()
                    S.serif = not S.serif; saveS(); K.refill(m, "Settings", items()) end },
                { text = "Pictures and thumbnails", mandatory = S.images and "on" or "off", callback = function()
                    S.images = not S.images; saveS(); K.refill(m, "Settings", items()) end },
                { text = "NSFW posts", mandatory = nsfwn[S.nsfw], callback = function()
                    K.choose("NSFW posts", { "Show everything", "Hide pictures (tap to show)", "Hide the posts" }, function(i)
                        S.nsfw = ({ "show", "hide", "hide_all" })[i]; saveS(); K.refill(m, "Settings", items()) end)
                end },
                { text = "Comment order", mandatory = sortName(S.csort), callback = function()
                    local n = {} for i, s in ipairs(SORTS) do n[i] = s[2] end
                    K.choose("Comment order", n, function(i) S.csort = SORTS[i][1]; saveS(); K.refill(m, "Settings", items()) end)
                end },
                { text = "Forget read posts (titles turn black again)", callback = function() S.visited = {}; saveS(); K.info("Done.", 2) end },
                { text = "Clear cached feeds", callback = function() A.clearCache(); K.info("Cache cleared.", 2) end },
            }
        end
        m = K.menu{ title = "Settings", items = items() }
        m.close_callback = function()
            -- re-layout the feed with the new text size / font
            if feedView and not feedView.closed then
                local keep = feedView.rows[feedView:pageStart(feedView.page)]
                feedView:setRows(feedRows(), keep)
                feedView:refresh(true)
            end
        end
    end

    local HELP = [[Reddit Client for the Kobo

READING
• Swipe left/right, or tap Prev / Next, to turn pages.
• Tap a post to read it with its comments. Tap a thumbnail to see the picture (galleries: swipe).
• Hold a post for vote, save, link and subreddit options.
• In comments, tap a name line to fold that thread, and tap the text for vote, reply and links.
• ☰ (top left) opens subreddits, search, favourites, settings and your account.
• Titles you've read turn grey.

WITHOUT SIGNING IN
The app reads Reddit's public feeds. That works out of the box, but Reddit allows only about one feed read a minute, so a new page or a post's comments can take a while. The app caches what it has loaded for 15 minutes and retries on its own. Scores aren't available, and comments come as a flat list.

SIGNING IN (optional)
Since November 2025 Reddit only lets approved apps use its API. If you have a Reddit app (reddit.com/prefs/apps, type "script"), enter its client ID (the code under the app's name), the secret, and your Reddit username and password. You then get scores, threaded comments, voting, saving, replying, your own front page, your subscriptions and inbox. If your account uses two-factor login, type your password as  password:123456  with the current code.
An "installed app" client ID with no secret also works for faster browsing without an account.

Typing on the Kobo is slow, so instead you can copy a file named login.txt into the hidden folder .kobotools/snoo on the Kobo (over USB) containing:
  client_id=...
  secret=...
  username=...
  password=...
The app imports it next time it starts and then deletes the file. Your details are kept only on the Kobo.]]

    function App.signIn()
        local MultiInputDialog = require("ui/widget/multiinputdialog")
        local dlg
        local c = A.cfg
        dlg = MultiInputDialog:new{
            title = "Sign in to Reddit",
            fields = {
                { description = "App client ID (from reddit.com/prefs/apps)", text = c.client_id, hint = "client ID" },
                { description = "App secret (blank for an 'installed app')", text = c.secret, hint = "secret", text_type = "password" },
                { description = "Reddit username (blank = browse without account)", text = c.username, hint = "username" },
                { description = "Password", text = c.password, hint = "password", text_type = "password" },
            },
            buttons = { {
                { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                { text = "Help", callback = function() K.viewer("Signing in", HELP, { font_size = 22 }) end },
                { text = "Sign in", is_enter_default = true, callback = function()
                    local v = dlg:getFields()
                    UIManager:close(dlg)
                    local old = {}
                    for k, val in pairs(A.cfg) do old[k] = val end
                    local trim = function(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
                    A.cfg.client_id, A.cfg.secret = trim(v[1]), trim(v[2])
                    A.cfg.username, A.cfg.password = trim(v[3]):gsub("^/?u/", ""), tostring(v[4] or "")
                    A.cfg.token, A.cfg.token_exp = nil, nil
                    if A.cfg.client_id == "" then
                        A.save()
                        K.info("No client ID: reading through public feeds.", 3)
                        App.load(homeFeed(), { force = true })
                        return
                    end
                    net("Signing in…", function()
                        local ok, err, wait = A.auth(true)
                        if not ok then return nil, err, wait end
                        if A.signedIn() then
                            local me, err2 = A.me()
                            if not me then return nil, err2 end
                            return me
                        end
                        return { name = false }
                    end, function(me)
                        A.save()
                        if me.name then
                            A.cfg.username = me.name
                            A.save()
                            K.info("Signed in as u/" .. me.name .. ".", 3)
                        else
                            K.info("Connected to Reddit's API (browsing without an account).", 3)
                        end
                        A.clearCache()
                        App.history = {}
                        App.load(homeFeed(), { force = true })
                    end, nil, function(err)
                        for k, val in pairs(old) do A.cfg[k] = val end
                        A.cfg.token = nil
                        A.save()
                        K.info("Sign-in failed: " .. tostring(err) .. "\n\nNothing was changed.", 8)
                    end)
                end },
            } },
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end
    function App.signOut()
        K.confirm("Sign out and forget the Reddit app details on this Kobo?", function()
            for _, k in ipairs({ "client_id", "secret", "username", "password" }) do A.cfg[k] = "" end
            A.cfg.token, A.cfg.token_exp = nil, nil
            A.save()
            App.history = {}
            App.load(homeFeed(), { force = true })
        end, "Sign out")
    end

    function App.menu()
        local m
        local items = {}
        local function add(text, cb, mand) items[#items + 1] = { text = text, mandatory = mand, callback = function() UIManager:close(m); safe(cb) end } end
        if #App.history > 0 then
            local prev = App.history[#App.history]
            add("‹  Back to " .. (prev.title or "previous"), function()
                table.remove(App.history)
                App.load(prev)
            end)
        end
        add("Home", function() go(homeFeed()) end, A.signedIn() and "your front page" or "favourites")
        add("Popular", function() go({ path = "/r/popular", title = "Popular", sort = "hot" }) end)
        add("All", function() go({ path = "/r/all", title = "All", sort = "hot" }) end)
        add("Go to a subreddit…", function()
            K.input("Go to subreddit", "e.g. kobo", function(t) App.openSub(t) end)
        end)
        add("Find subreddits…", function()
            K.input("Find subreddits", "topic, e.g. gardening", function(q)
                if q:gsub("%s", "") == "" then return end
                net("Searching…", function() return A.searchSubs(q) end, function(list) subList("Subreddits: " .. q, list) end)
            end)
        end)
        add("Search posts…", function()
            K.input((F.feed and F.feed.sub) and ("Search r/" .. F.feed.sub) or "Search Reddit", "words to find", function(q)
                if q:gsub("%s", "") == "" then return end
                local path = (F.feed and F.feed.sub) and ("/r/" .. F.feed.sub) or ""
                go({ q = q, path = path, title = "“" .. q .. "”", sort = "hot", t = "all" })
            end)
        end)
        if A.signedIn() then
            add("My subscriptions", function()
                net("Loading subscriptions…", function() return A.subscriptions() end, function(list) subList("Subscriptions", list) end)
            end)
            add("Saved posts", function() go({ path = "/user/" .. A.cfg.username .. "/saved", title = "Saved", sort = "new", user = true }) end)
            add("Inbox", function() App.inbox() end)
            add("My posts", function() App.openUser(A.cfg.username) end)
        end
        -- favourites
        local cur = F.feed and F.feed.sub
        if cur and not isFav(cur) then
            add("☆  Add r/" .. cur .. " to favourites", function() table.insert(S.favs, cur); saveS(); K.info("Added.", 2) end)
        end
        for i, f in ipairs(S.favs) do
            items[#items + 1] = { text = "★  r/" .. f, callback = function() UIManager:close(m); App.openSub(f) end,
                hold_callback = function()
                    K.confirm("Remove r/" .. f .. " from favourites?", function()
                        table.remove(S.favs, i); saveS(); UIManager:close(m); App.menu()
                    end, "Remove")
                end }
        end
        add("+  Add a favourite…", function()
            K.input("Add favourite subreddit", "e.g. history", function(t)
                t = t:gsub("^%s*/?r/", ""):gsub("[/%s]", "")
                if t ~= "" and not isFav(t) then table.insert(S.favs, t); saveS(); K.info("Added r/" .. t .. ".", 2) end
            end)
        end)
        add("Settings", settingsMenu)
        if A.signedIn() then
            add("Account: u/" .. A.cfg.username, function()
                K.choose("u/" .. A.cfg.username, { "Change sign-in details", "Sign out" }, function(i)
                    if i == 1 then App.signIn() else App.signOut() end
                end)
            end, "signed in")
        elseif A.isApi() then
            add("Account: sign in…", App.signIn, "API, no account")
        else
            add("Account: sign in…", App.signIn, "optional")
        end
        add("Help", function() K.viewer("Reddit Client", HELP, { font_size = 22 }) end)
        add("✕  Exit Reddit", function() feedView:close() end)
        m = K.menu{ title = "Reddit  (hold a ★ to remove)", items = items, per_page = 12 }
    end

    function App.inbox()
        net("Loading inbox…", function() return A.inbox() end, function(list)
            local items, m = {}, nil
            for _, msg in ipairs(list) do
                local body = msg.body:gsub("%s+", " ")
                items[#items + 1] = {
                    text = (msg.new and "● " or "") .. "u/" .. msg.author .. ": " .. (msg.link_title or msg.subject) .. "\n" .. body,
                    mandatory = T.ago(msg.created),
                    callback = function()
                        if msg.new then msg.new = false; pcall(A.markRead, msg.name) end
                        local btns = { {
                            { text = "Open thread", callback = function()
                                local id = (msg.context or ""):match("/comments/(%w+)/")
                                if not id then return K.info("No thread for this message.") end
                                net("Opening…", function() return A.postById(id) end, function(p)
                                    UIManager:close(m)
                                    App.openPost(p)
                                end)
                            end },
                            { text = "✎ Reply", callback = function()
                                compose("Reply to u/" .. msg.author, function(text)
                                    net("Sending…", function() return A.reply(msg.name, text) end, function() K.info("Reply sent.", 2) end)
                                end)
                            end },
                        } }
                        K.viewer("u/" .. msg.author .. " · " .. (msg.link_title or msg.subject), msg.body, { buttons = btns, font_size = 24 })
                    end,
                }
            end
            if #items == 0 then items[1] = { text = "Your inbox is empty." } end
            m = K.menu{ title = "Inbox", items = items, multiline = true, max_lines = 3, per_page = 8 }
        end)
    end

    -- ------------------------------------------------------------ build the feed view
    feedView = Pager:new{
        title = "Reddit",
        left = { text = "☰", cb = function() App.menu() end },
        right = { text = "✕", cb = function(self_) self_:close() end },
        on_title = function() App.menu() end,
        tabs = function()
            local out = {}
            local feed = F.feed or {}
            for _, s in ipairs(sortsFor(feed)) do
                local lbl = s[2]
                if s[1] == "top" and feed.sort == "top" then
                    for _, x in ipairs(TOPS) do if x[1] == (feed.t or S.top_t) then lbl = "Top·" .. x[2] end end
                end
                out[#out + 1] = { lbl, feed.sort == s[1] }
            end
            out[#out + 1] = { "Reload", false }
            return out
        end,
        on_tab = function(_, i)
            local feed = F.feed
            local sorts = sortsFor(feed)
            if i > #sorts then return App.load(feed, { force = true }) end
            local s = sorts[i][1]
            if s == "top" and (feed.sort == "top" or feed.q) then
                local n = {} for k, x in ipairs(TOPS) do n[k] = x[2] end
                return K.choose("Top posts of…", n, function(k)
                    local nf = {} for kk, vv in pairs(feed) do nf[kk] = vv end
                    nf.sort, nf.t = "top", TOPS[k][1]
                    S.top_t = nf.t; saveS()
                    App.load(nf)
                end)
            end
            local nf = {} for kk, vv in pairs(feed) do nf[kk] = vv end
            nf.sort = s
            if s == "top" then nf.t = S.top_t end
            App.load(nf)
        end,
        more_available = function() return F.after ~= nil end,
        on_end = function() if F.after then App.load(F.feed, { more = true }) end end,
        footer_label = function(self_)
            local total = self_:lastKnown()
            local s = "Page " .. self_.page .. (total and (" of " .. total) or "")
            if not A.isApi() then s = s .. " · feeds" end
            return s
        end,
        on_close = function()
            F.token = nil
            for i = #App.stack, 1, -1 do pcall(function() App.stack[i]:close() end) end
            I.stop()
            pcall(saveS)
            on_close()
        end,
    }
    App.push(feedView)
    local start = st:readSetting("last_feed")
    if type(start) ~= "table" or (start.home and true) then start = homeFeed() end
    F.feed = start
    if A.imported then
        UIManager:nextTick(function()
            K.info("Imported login.txt — signing in…", 2)
            net("Signing in…", function()
                local ok, err, wait = A.auth(true)
                if not ok then return nil, err, wait end
                if A.signedIn() then return A.me() end
                return { name = false }
            end, function(me)
                if me.name then A.cfg.username = me.name; A.save(); K.info("Signed in as u/" .. me.name .. ".", 3) end
                App.load(homeFeed(), { force = true })
            end, nil, function(err)
                local msg = "login.txt sign-in failed: " .. tostring(err)
                if not tostring(err):find("^network error") and A.prev_cfg then
                    -- Reddit said no: go back to what worked before
                    for k in pairs(A.cfg) do A.cfg[k] = nil end
                    for k, v in pairs(A.prev_cfg) do A.cfg[k] = v end
                    A.save()
                    msg = msg .. "\n\nThe details were not kept; fix them via ☰ → Account."
                end
                K.info(msg, 10)
                App.load(homeFeed())
            end)
        end)
    else
        App.load(start)
    end
end

_G.KT_APPS.snoo = function(on_close)
    local ok, err = pcall(openApp, on_close)
    if not ok then
        require("logger").err("kt_snoo:", err)
        local UIManager = require("ui/uimanager")
        local InfoMessage = require("ui/widget/infomessage")
        UIManager:show(InfoMessage:new{ text = "Reddit Client failed to start:\n" .. tostring(err) })
        UIManager:scheduleIn(4, function() on_close() end)
    end
end

return WidgetContainer:extend{ name = "kt_snoo", is_doc_only = false }
