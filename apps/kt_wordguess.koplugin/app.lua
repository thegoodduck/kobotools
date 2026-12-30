-- ===== kobotools mini game kit (shared, inlined per plugin) =====
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local RenderText = require("ui/rendertext")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = { BLACK = Blitbuffer.COLOR_BLACK, WHITE = Blitbuffer.COLOR_WHITE,
            G1 = Blitbuffer.COLOR_GRAY_2, G2 = Blitbuffer.COLOR_GRAY_5, G3 = Blitbuffer.COLOR_GRAY_E }
local _scale
function K.face(px)
    _scale = _scale or (Screen:scaleBySize(1000) / 1000)
    return Font:getFace("cfont", math.max(6, px / _scale))
end

-- draw text centred on (cx,cy) (align "l": cx is left edge, "r": right edge). Returns width.
function K.text(bb, str, cx, cy, px, o)
    o = o or {}
    str = tostring(str)
    local face = K.face(px)
    local cap = RenderText:sizeUtf8Text(0, nil, face, "H", true, o.bold).y_top
    local w = RenderText:sizeUtf8Text(0, nil, face, str, true, o.bold).x
    local x = cx - w / 2
    if o.align == "l" then x = cx elseif o.align == "r" then x = cx - w end
    RenderText:renderUtf8Text(bb, math.floor(x + 0.5), math.floor(cy + cap / 2 + 0.5), face, str, true, o.bold, o.color or K.BLACK)
    return w
end

function K.textWidth(str, px, bold)
    return RenderText:sizeUtf8Text(0, nil, K.face(px), tostring(str), true, bold).x
end

function K.line(bb, x1, y1, x2, y2, t, c)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local h = t / 2
    for i = 0, n do
        bb:paintRect(math.floor(x1 + dx * i / n - h + 0.5), math.floor(y1 + dy * i / n - h + 0.5), t, t, c or K.BLACK)
    end
end

function K.triangle(bb, cx, cy, r, c)  -- filled, pointing up
    local top, bot = cy - r, cy + r * 0.8
    local hh = bot - top
    for y = 0, math.floor(hh) do
        local half = (r * 1.05) * (y / hh)
        bb:paintRect(math.floor(cx - half), math.floor(top + y), math.max(1, math.floor(half * 2)), 1, c or K.BLACK)
    end
end

function K.diamond(bb, cx, cy, r, c)
    for y = -r, r do
        local half = r - math.abs(y)
        bb:paintRect(cx - half, cy + y, half * 2 + 1, 1, c or K.BLACK)
    end
end

-- framed box
function K.box(bb, x, y, w, h, bw, c)
    bb:paintRect(x, y, w, bw, c or K.BLACK); bb:paintRect(x, y + h - bw, w, bw, c or K.BLACK)
    bb:paintRect(x, y, bw, h, c or K.BLACK); bb:paintRect(x + w - bw, y, bw, h, c or K.BLACK)
end

-- Base full-screen game widget. Subclass with :extend{ name=..., drawGame=function(self, bb) end }
local Game = InputContainer:extend{ covers_fullscreen = true }
function Game:init()
    self.W, self.H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.W, h = self.H }
    self.ges_events = { KtTap = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    self.hits = {}
    if self.onInit then self:onInit() end
end
function Game:onKtTap(_, ges)
    if not ges or not ges.pos then return true end
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if ges.pos.x >= h.x and ges.pos.x < h.x + h.w and ges.pos.y >= h.y and ges.pos.y < h.y + h.h then
            h.fn(ges.pos.x - h.x, ges.pos.y - h.y)
            return true
        end
    end
    return true
end
function Game:hit(x, y, w, h, fn) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn } end
function Game:paintTo(bb, x, y)
    bb:paintRect(0, 0, self.W, self.H, K.WHITE)
    self.hits = {}
    self:drawGame(bb)
end
function Game:refresh(mode) UIManager:setDirty(self, mode or "ui") end
function Game:button(bb, x, y, w, h, label, fn, o)
    o = o or {}
    local KK = package.loaded["ktkit"]
    if o.selected then
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(32, 144, 48, 0xFF), 12) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 12) end
    else
        if KK then KK.rrect(bb, x, y, w, h, Blitbuffer.ColorRGB32(221, 245, 221, 0xFF), 12) end
        bb:paintBorder(x, y, w, h, o.bw or 4, K.BLACK, 12, true)
    end
    K.text(bb, label, x + w / 2, y + h / 2, o.px or 34, { bold = true, color = o.selected and K.WHITE or K.BLACK })
    if fn then self:hit(x, y, w, h, fn) end
end
-- standard title + status line. Returns y below header.
function Game:header(bb, title, status)
    local KK = package.loaded["ktkit"]
    if KK then
        KK.fill(bb, 0, 0, self.W, 128, Blitbuffer.ColorRGB32(32, 144, 48, 0xFF))
        K.text(bb, title, self.W / 2, 64, 60, { bold = true, color = K.WHITE })
    else
        K.text(bb, title, self.W / 2, 70, 60, { bold = true })
        bb:paintRect(40, 118, self.W - 80, 4, K.BLACK)
    end
    K.text(bb, status or "", self.W / 2, 175, 42, { bold = false })
    return 215
end
-- bottom bar of buttons: list of {label, fn, selected}. Returns top y of bar.
function Game:bottomBar(bb, items, h)
    h = h or 110
    local n = #items
    local gap = 20
    local w = math.floor((self.W - 80 - gap * (n - 1)) / n)
    local y = self.H - h - 40
    for i, it in ipairs(items) do
        self:button(bb, 40 + (i - 1) * (w + gap), y, w, h, it[1], it[2], { selected = it[3] })
    end
    return y
end
function Game:close()
    UIManager:close(self)
    if self.on_close then self.on_close() end
end

local function ktSettings(app)
    local KT = package.loaded["kt_common"]
    local dir = KT and KT.dataDir(app) or "/tmp"
    return require("luasettings"):open(dir .. "/state.lua")
end
-- ===== end kit =====

-- ===== Word Guess =====
-- ENGINE START
local WORDS_TEXT = ""
    .. "about actor after agree alarm alert allow along angry apron argue arise armor avoid award badge "
    .. "basic beard begin below berry black blame blank blast bleak bless block bloom board bonus booth "
    .. "brain brand bread break breed bride bring broke broom brush build bunch buyer cable canal candy "
    .. "canoe carve cause chair champ chart cheap cheek chess chief chill chime choir civic clash clean "
    .. "clerk cliff cloak close cloud coach color comet comic couch count cover craft crash crazy crest "
    .. "cross crown crush curve cycle daisy dealt debut delay dense diary ditch dodge dough draft drain "
    .. "drama drawn dress drift drink drown eager early eight elder email empty enemy enter equal essay "
    .. "every exist fable fairy false fault fence ferry fever field fifty final flame fleet float flood "
    .. "flour flush force forge forth forum frame fresh frost fully giant glass globe glove grade grain "
    .. "grand grape grasp grave green grief grind group grown guess guide guilt habit harsh haunt heavy "
    .. "hello honey horse house humor ideal imply index inner irony ivory jewel judge knife known labor "
    .. "later layer lease least leave lemon light linen local logic lover loyal lunch magic maker maple "
    .. "march maybe meant media mercy merit metal might minus model month moral motor mouse movie naked "
    .. "nerve newly noble north nurse ocean often olive onion orbit organ outer paint panic party patch "
    .. "peace pearl penny phase phone piano pilot pitch place plane plate point porch power price pride "
    .. "prime prize proud punch queen quick quite radio rally range ratio reach react realm refer reply "
    .. "ridge right rival roast robot rough route royal rugby rural salad scale scene scope scout sense "
    .. "seven shake shape share shark sheep shelf shift shirt shoot short shown silly sixth skill skirt "
    .. "skull slice slope smart smile snack solar solve sound space spark speak speed spend spike split "
    .. "spoon spray stack stage stake stand start state steak steel steer stick still stone store story "
    .. "strap strip study stuff style suite super swear sweep swept swing table teach thank there thick "
    .. "thing third those threw thumb tight title today tooth total tough towel tower trace trade train "
    .. "trash trend tribe tried truck trunk truth tulip twice uncle union unity upper urban usual value "
    .. "vault verse vigor villa viral visit vivid voice wagon waste water weave weird wheat where which "
    .. "while whole width woman worry worst would woven write yacht young youth zebra "local WORDS = {}
for w in WORDS_TEXT:gmatch("%a+") do WORDS[#WORDS + 1] = w:upper() end
local MAXG = 6
local ROWS_KB = { "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM" }

local function evaluate(guess, word)
    local res, left = {}, {}
    for i = 1, 5 do
        local g, w = guess:sub(i, i), word:sub(i, i)
        if g == w then res[i] = "c" else res[i] = "a"; left[w] = (left[w] or 0) + 1 end
    end
    for i = 1, 5 do
        if res[i] == "a" then
            local g = guess:sub(i, i)
            if (left[g] or 0) > 0 then res[i] = "p"; left[g] = left[g] - 1 end
        end
    end
    return res
end

local function todayKey() return os.date("%Y%m%d") end
-- daily word: every word once per round of #WORDS days, in an order shuffled per round, so it is
-- the same for everyone on a date and a word does not come back within weeks (the old hash of the
-- date walked the list in two alternating strides and repeated words after about two months)
local function dayCount(key) -- days since 2000-03-01 from "YYYYMMDD" (civil calendar, no time zones)
    local y, m, d = tonumber(key:sub(1, 4)), tonumber(key:sub(5, 6)), tonumber(key:sub(7, 8))
    if m <= 2 then y, m = y - 1, m + 12 end
    return (y - 2000) * 365 + math.floor((y - 2000) / 4) - math.floor((y - 2000) / 100) + math.floor((y - 2000) / 400)
        + math.floor((153 * (m - 3) + 2) / 5) + d - 1
end
local function shuffled(round) -- Fisher-Yates with an exact LCG (multiplier split so no product passes 2^53)
    local t = {}
    for i = 1, #WORDS do t[i] = i end
    local r = round % 2147483648
    for i = #t, 2, -1 do
        r = ((r * 16838 % 32768) * 65536 + r * 20077 + 12345) % 2147483648
        local j = math.floor(r / 2147483648 * i) + 1
        t[i], t[j] = t[j], t[i]
    end
    return t
end
local order, orderRound = nil, nil
local GAP = 30 -- the end of one round and the start of the next share no word
local function dailyWordFor(key)
    local days = dayCount(key)
    local round = math.floor(days / #WORDS)
    if orderRound ~= round then
        order, orderRound = shuffled(round), round
        local prev = shuffled(round - 1) -- its last GAP entries are never moved, so this matches what was shown
        local tail = {}
        for i = #prev - GAP + 1, #prev do tail[prev[i]] = true end
        local j = math.floor(#order / 2)
        for i = 1, GAP do
            if tail[order[i]] then
                while tail[order[j]] do j = j + 1 end
                order[i], order[j] = order[j], order[i]
                j = j + 1
            end
        end
    end
    return WORDS[order[days % #WORDS + 1]]
end
local function dailyWord() return dailyWordFor(todayKey()) end
-- ENGINE END

local GREY_P = Blitbuffer.COLOR_GRAY_B
local GREY_A = Blitbuffer.COLOR_GRAY_7

local WG = Game:extend{ name = "kt_wordguess_screen" }

local function newStats()
    return { played = 0, wins = 0, streak = 0, maxstreak = 0, dist = { 0, 0, 0, 0, 0, 0 } }
end

function WG:onInit()
    self.set = ktSettings("wordguess")
    self.stats = self.set:readSetting("stats") or newStats()
    self.stats.dist = self.stats.dist or { 0, 0, 0, 0, 0, 0 }
    self.mode = self.set:readSetting("mode") == "daily" and "daily" or "random"
    self:load()
end

function WG:save()
    self.set:saveSetting("stats", self.stats)
    self.set:saveSetting("mode", self.mode)
    if self.mode == "daily" then
        self.set:saveSetting("daily", { date = todayKey(), word = self.word, guesses = self.guesses })
    else
        self.set:saveSetting("rand", { word = self.word, guesses = self.guesses })
    end
    self.set:flush()
end

function WG:load()
    self.cur = ""
    self.msg = nil
    self.showStats = false
    local g
    if self.mode == "daily" then
        self.word = dailyWord()
        local d = self.set:readSetting("daily")
        g = (type(d) == "table" and d.date == todayKey() and type(d.guesses) == "table") and d.guesses or {}
        -- a daily game saved with its word (since Dec 2026) goes on with that word, even if the pick changes
        if #g > 0 and type(d.word) == "string" and #d.word == 5 then self.word = d.word end
    else
        local r = self.set:readSetting("rand")
        if type(r) == "table" and type(r.word) == "string" and #r.word == 5 and type(r.guesses) == "table" then
            self.word, g = r.word, r.guesses
        else
            self.word, g = WORDS[math.random(#WORDS)], {}
        end
    end
    self.guesses = g
    self:updateDone()
end

function WG:updateDone()
    self.done = nil
    local n = #self.guesses
    if n > 0 and self.guesses[n] == self.word then self.done = "win"
    elseif n >= MAXG then self.done = "lose" end
end

function WG:newRandom()
    local last = self.word
    local w
    repeat w = WORDS[math.random(#WORDS)] until w ~= last
    self.mode = "random"
    self.word, self.guesses, self.cur, self.msg, self.showStats = w, {}, "", nil, false
    self.done = nil
    self:save()
end

function WG:setMode(m)
    if m == "random" and self.mode == "random" then self:newRandom(); return end
    if m == self.mode then return end
    self:save()
    self.mode = m
    self:load()
    self:save()
end

function WG:letterStates()
    local st = {}
    local rank = { a = 1, p = 2, c = 3 }
    for _, g in ipairs(self.guesses) do
        local ev = evaluate(g, self.word)
        for i = 1, 5 do
            local l = g:sub(i, i)
            if not st[l] or rank[ev[i]] > rank[st[l]] then st[l] = ev[i] end
        end
    end
    return st
end

function WG:finish(win, n)
    local s = self.stats
    s.played = s.played + 1
    if win then
        s.wins = s.wins + 1
        s.streak = s.streak + 1
        if s.streak > s.maxstreak then s.maxstreak = s.streak end
        s.dist[n] = (s.dist[n] or 0) + 1
    else
        s.streak = 0
    end
end

function WG:press(l)
    if self.done then return end
    self.msg = nil
    if l == "DEL" then
        self.cur = self.cur:sub(1, -2)
    elseif l == "ENTER" then
        if #self.cur < 5 then
            self.msg = "Need five letters"
        else
            self.guesses[#self.guesses + 1] = self.cur
            self.cur = ""
            self:updateDone()
            if self.done then
                self:finish(self.done == "win", #self.guesses)
                self:save()
                self:refresh("full")
                return
            end
            self:save()
            self:refresh("ui")
            return
        end
    elseif #self.cur < 5 then
        self.cur = self.cur .. l
    end
    self:refresh("ui")
end

-- draw one letter cell; state: "c" correct, "p" present, "a" absent, "t" typed, nil empty
function WG:cell(bb, x, y, w, h, letter, state, px)
    local fg = K.BLACK
    local KK = package.loaded["ktkit"]
    if state == "c" then
        if KK then KK.rrect(bb, x, y, w, h, KK.C.green, 8) else bb:paintRoundedRect(x, y, w, h, K.BLACK, 8) end
        fg = K.WHITE
    elseif state == "p" then
        if KK then KK.rrect(bb, x, y, w, h, KK.C.yellow, 8) else bb:paintRoundedRect(x, y, w, h, GREY_P, 8) end
        K.box(bb, x, y, w, h, 2, K.BLACK)
    elseif state == "a" then
        K.box(bb, x, y, w, h, 3, GREY_A); fg = GREY_A
    elseif state == "t" then
        K.box(bb, x, y, w, h, 5, K.BLACK)
    else
        K.box(bb, x, y, w, h, 2, Blitbuffer.COLOR_GRAY_B)
    end
    if letter and letter ~= "" then
        K.text(bb, letter, x + w / 2, y + h / 2 - (state == "p" and 4 or 0), px, { bold = true, color = fg })
        if state == "p" then
            local uw = math.floor(w * 0.5)
            bb:paintRect(x + math.floor((w - uw) / 2), y + h - math.floor(h * 0.2), uw, math.max(4, math.floor(h * 0.06)), K.BLACK)
        end
    end
end

function WG:drawStats(bb)
    local s = self.stats
    local x, y, w, h = 80, 230, self.W - 160, 800
    bb:paintRect(x, y, w, h, K.WHITE)
    K.box(bb, x, y, w, h, 6, K.BLACK)
    K.text(bb, "STATISTICS", self.W / 2, y + 60, 50, { bold = true })
    local pct = s.played > 0 and math.floor(s.wins * 100 / s.played + 0.5) or 0
    local vals = { { s.played, "Played" }, { pct .. "%", "Win %" }, { s.streak, "Streak" }, { s.maxstreak, "Best" } }
    local cw = (w - 40) / 4
    for i, v in ipairs(vals) do
        local cx = x + 20 + (i - 0.5) * cw
        K.text(bb, v[1], cx, y + 150, 64, { bold = true })
        K.text(bb, v[2], cx, y + 205, 32, {})
    end
    K.text(bb, "Guess distribution", self.W / 2, y + 280, 36, { bold = true })
    local mx = 1
    for i = 1, MAXG do mx = math.max(mx, s.dist[i] or 0) end
    for i = 1, MAXG do
        local ry = y + 320 + (i - 1) * 62
        K.text(bb, i, x + 50, ry + 25, 36, { bold = true })
        local bw = math.max(40, math.floor((w - 220) * (s.dist[i] or 0) / mx))
        bb:paintRect(x + 90, ry, bw, 50, K.BLACK)
        K.text(bb, s.dist[i] or 0, x + 90 + bw - 14, ry + 25, 34, { bold = true, color = K.WHITE, align = "r" })
    end
    K.text(bb, "(tap anywhere to close)", self.W / 2, y + h - 40, 30, {})
end

function WG:drawGame(bb)
    local status
    if self.msg then status = self.msg
    elseif self.done == "win" then status = "Solved in " .. #self.guesses .. " of " .. MAXG .. "!"
    elseif self.done == "lose" then status = "The word was " .. self.word
    else status = (self.mode == "daily" and "Daily puzzle" or "Random puzzle") .. "  -  guess " .. (#self.guesses + 1) .. " of " .. MAXG end
    local KK = package.loaded["ktkit"]
    if KK then KK.fill(bb, 0, 0, self.W, 118, KK.C.green); K.text(bb, "Word Guess", self.W / 2, 58, 56, { bold = true, color = K.WHITE })
    else K.text(bb, "Word Guess", self.W / 2, 62, 56, { bold = true }); bb:paintRect(40, 105, self.W - 80, 4, K.BLACK) end
    K.text(bb, status, self.W / 2, 148, 40, {})
    local cs, gap = 118, 8
    local gx = math.floor((self.W - (5 * cs + 4 * gap)) / 2)
    local gy = 190
    for r = 1, MAXG do
        local g = self.guesses[r]
        local ev = g and evaluate(g, self.word)
        for c = 1, 5 do
            local x, y = gx + (c - 1) * (cs + gap), gy + (r - 1) * (cs + gap)
            if g then
                self:cell(bb, x, y, cs, cs, g:sub(c, c), ev[c], 64)
            elseif r == #self.guesses + 1 and not self.done then
                local l = self.cur:sub(c, c)
                self:cell(bb, x, y, cs, cs, l, l ~= "" and "t" or nil, 64)
            else
                self:cell(bb, x, y, cs, cs, nil, nil, 64)
            end
        end
    end
    -- keyboard
    local st = self:letterStates()
    local kw, kh, kg = 92, 100, 6
    local ky = 965
    for ri, row in ipairs(ROWS_KB) do
        local keys = {}
        for i = 1, #row do keys[#keys + 1] = { row:sub(i, i), kw } end
        if ri == 3 then
            table.insert(keys, 1, { "ENTER", 141 })
            keys[#keys + 1] = { "DEL", 141 }
        end
        local tw = -kg
        for _, k in ipairs(keys) do tw = tw + k[2] + kg end
        local x = math.floor((self.W - tw) / 2)
        for _, k in ipairs(keys) do
            local lab = k[1]
            if #lab == 1 then
                self:cell(bb, x, ky, k[2], kh, lab, st[lab], 42)
            else
                K.box(bb, x, ky, k[2], kh, 4, K.BLACK)
                K.text(bb, lab == "ENTER" and "Enter" or "Del", x + k[2] / 2, ky + kh / 2, 30, { bold = true })
            end
            self:hit(x, ky, k[2], kh, function() self:press(lab) end)
            x = x + k[2] + kg
        end
        ky = ky + kh + 8
    end
    local bh = 90
    local by = self.H - bh - 40
    local items = {
        { "Random", function() self:setMode("random"); self:refresh("full") end, self.mode == "random" },
        { "Daily", function() self:setMode("daily"); self:refresh("full") end, self.mode == "daily" },
        { "Stats", function() self.showStats = true; self:refresh("ui") end },
        { "Exit", function() self:close() end },
    }
    local n, bgap = #items, 16
    local bw = math.floor((self.W - 80 - bgap * (n - 1)) / n)
    for i, it in ipairs(items) do
        self:button(bb, 40 + (i - 1) * (bw + bgap), by, bw, bh, it[1], it[2], { selected = it[3], px = 32 })
    end
    if self.showStats then
        self:drawStats(bb)
        self:hit(0, 0, self.W, self.H, function() self.showStats = false; self:refresh("ui") end)
    end
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local w = WG:new{ on_close = on_close }
    UIManager:show(w)
end
return __kt_app
