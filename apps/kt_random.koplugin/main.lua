-- (shared helper block, duplicated per app on purpose: each plugin is self-contained)
local Device = require("device")
local Screen = Device.screen
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local InfoMessage = require("ui/widget/infomessage")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")

local H = {}

local function kt()
    return package.loaded["kt_common"]
end

-- Persistent LuaSettings for this app (falls back to a temp dir if kt_common is missing).
function H.settings(app)
    local dir
    local K = kt()
    if K and K.dataDir then
        local ok, d = pcall(K.dataDir, app)
        if ok then dir = d end
    end
    dir = dir or ("/tmp/kobotools-" .. app)
    if not dir:find("^/mnt") then pcall(function() require("libs/libkoreader-lfs").mkdir(dir) end) end
    return require("luasettings"):open(dir .. "/settings.lua")
end

function H.info(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout or 4 })
end

-- Full-screen list. o = { title, items, on_close, left_icon, on_left, per_page, font_size }
-- Items: { text=, mandatory=, callback=, bold=, dim=, hold_callback= }
-- Only the root menu gets on_close (quits the app); sub-menus just close.
function H.menu(o)
    local m = (o.max_lines and require("ktkit").tallMenu() or Menu):new{
        title = o.title,
        item_table = o.items or {},
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        is_borderless = true,
        is_popout = false,
        is_enable_shortcut = false,
        items_per_page = o.per_page or 9,
        items_font_size = o.font_size,
        items_mandatory_font_size = o.mandatory_font_size,
        title_bar_left_icon = o.left_icon,
        close_callback = o.on_close,
        multilines_show_more_text = o.multiline,
        items_max_lines = o.max_lines,
        single_line = o.single_line,
    }
    m.onMenuSelect = function(_self, item)
        if item.callback then
            local ok, err = pcall(item.callback)
            if not ok then
                logger.err("kobotools menu callback:", err)
                H.info("Error: " .. tostring(err))
            end
        end
        return true
    end
    m.onMenuHold = function(_self, item)
        if item.hold_callback then pcall(item.hold_callback) end
        return true
    end
    if o.on_left then m.onLeftButtonTap = o.on_left end
    UIManager:show(m)
    return m
end

function H.close(w)
    if w then UIManager:close(w) end
end

-- Replace menu content in place.
function H.refill(m, title, items)
    m:switchItemTable(title, items)
end

function H.viewer(title, text, opts)
    opts = opts or {}
    local TextViewer = require("ui/widget/textviewer")
    local size = opts.font_size or 26
    local v = TextViewer:new{
        title = title,
        text = text,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        text_type = "general",
        text_types = { general = { monospace_font = opts.mono or false, font_size = size, justified = false } },
        buttons_table = opts.buttons,
        add_default_buttons = opts.buttons and true or nil,
        auto_para_direction = true,
    }
    UIManager:show(v)
    return v
end

function H.input(title, hint, cb, initial, numeric)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = title,
        input = initial or "",
        input_hint = hint,
        input_type = numeric and "number" or nil,
        buttons = {{
            { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "OK", is_enter_default = true, callback = function()
                local t = dlg:getInputText()
                UIManager:close(dlg)
                cb(t)
            end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function H.confirm(text, ok_cb, ok_text)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{ text = text, ok_text = ok_text or "OK", ok_callback = ok_cb })
end

-- Run fn(); when online. Shows "text" while working. done(a, b) gets fn's results.
function H.work(text, fn, done)
    local function go()
        local msg = InfoMessage:new{ text = text }
        UIManager:show(msg)
        UIManager:forceRePaint()
        local ok, a, b = pcall(fn)
        UIManager:close(msg)
        UIManager:forceRePaint()
        if not ok then
            logger.err("kobotools work:", a)
            H.info("Error: " .. tostring(a), 5)
            return
        end
        if done then
            local ok2, err = pcall(done, a, b)
            if not ok2 then
                logger.err("kobotools done:", err)
                H.info("Error: " .. tostring(err), 5)
            end
        end
    end
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.runWhenOnline then
        NetworkMgr:runWhenOnline(go)
    else
        go()
    end
end

-- Blocking HTTP GET (follows redirects). Returns body or nil, errmsg. Never throws.
function H.fetch(url, headers)
    local ok, body, err = pcall(function()
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local hdrs = headers or { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" }
        for _hop = 1, 6 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(12, 40)
            local r, code, rh = http.request{
                url = url,
                method = "GET",
                headers = hdrs,
                sink = socketutil.table_sink(sink),
            }
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(code) end
            if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and rh and rh.location then
                local loc = rh.location
                if loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc end
                url = loc
            else
                if code ~= 200 then return nil, "HTTP " .. tostring(code) end
                return table.concat(sink)
            end
        end
        return nil, "too many redirects"
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(body)
    end
    return body, err
end

-- GET + JSON decode. Returns table or nil, errmsg.
function H.getJSON(url)
    local body, err = H.fetch(url)
    if not body then return nil, err end
    local ok, data = pcall(function() return require("json").decode(body) end)
    if not ok or type(data) ~= "table" then return nil, "bad response" end
    return data
end

function H.urlencode(s)
    return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", hellip = "...",
    mdash = "-", ndash = "-", lsquo = "'", rsquo = "'", ldquo = '"', rdquo = '"', copy = "(c)",
    laquo = "<<", raquo = ">>", bull = "*", middot = "-", euro = "EUR", trade = "TM", reg = "(R)" }

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64) end
    return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
        0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end

function H.decodeEntities(s)
    s = s:gsub("&#[xX](%x+);", function(h) local n = tonumber(h, 16); return n and utf8char(n) or "" end)
    s = s:gsub("&#(%d+);", function(d) local n = tonumber(d); return n and utf8char(n) or "" end)
    s = s:gsub("&(%a+);", function(name) return ENT[name] or ENT[name:lower()] or ("&" .. name .. ";") end)
    return s
end

-- Tolerant HTML -> plain text.
function H.html2text(s)
    if not s or s == "" then return "" end
    s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    s = s:gsub("<!%-%-.-%-%->", "")
    s = s:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
    s = s:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
    s = s:gsub("</[pP]>", "\n\n")
    s = s:gsub("<[pP][%s>/][^>]*>", "\n\n")
    s = s:gsub("<[pP]>", "\n\n")
    s = s:gsub("</[dD][iI][vV]>", "\n")
    s = s:gsub("</[hH]%d>", "\n\n")
    s = s:gsub("<[hH]%d[^>]*>", "\n\n")
    s = s:gsub("<[lL][iI][^>]*>", "\n * ")
    s = s:gsub("<[pP][rR][eE][^>]*>", "\n")
    s = s:gsub("</[pP][rR][eE]>", "\n")
    s = s:gsub("<[aA]%s[^>]-[hH][rR][eE][fF]%s*=%s*[\"']([^\"']*)[\"'][^>]*>(.-)</[aA]>", function(href, txt)
        local plain = txt:gsub("<[^>]*>", "")
        if plain == "" or plain == href or not href:find("^https?://") then return plain end
        return plain .. " [" .. href .. "]"
    end)
    s = s:gsub("<[^>]*>", "")
    s = H.decodeEntities(s)
    s = s:gsub("\r", "")
    s = s:gsub("[ \t]+\n", "\n")
    s = s:gsub("\n[ \t]+", "\n")
    s = s:gsub("\n\n\n+", "\n\n")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- Word-wrap (byte based, good enough) with a per-line prefix.
function H.wrap(text, width, prefix)
    prefix = prefix or ""
    local out = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            if #line + #word + 1 > width and line ~= "" then
                out[#out + 1] = prefix .. line
                line = word
            else
                line = (line == "") and word or (line .. " " .. word)
            end
        end
        out[#out + 1] = prefix .. line
    end
    return table.concat(out, "\n")
end

function H.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function H.register(name, fn)
    _G.KT_APPS = rawget(_G, "KT_APPS") or {}
    _G.KT_APPS[name] = fn
end
-- (end shared helper block)

local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TitleBar = require("ui/widget/titlebar")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")

----------------------------------------------------------------------------------------------
-- Randomness: /dev/urandom when available, math.random otherwise.
----------------------------------------------------------------------------------------------
local urandom = io.open("/dev/urandom", "rb")
math.randomseed(os.time() + math.floor((os.clock() * 1000000) % 1000000))

-- uniform integer in [1, n], n up to ~2.8e14
local function rnd(n)
    n = math.floor(n)
    if n <= 1 then return 1 end
    if urandom then
        local range = 281474976710656 -- 2^48
        local limit = range - (range % n)
        for _try = 1, 50 do
            local b = urandom:read(6)
            if not b or #b < 6 then break end
            local v = 0
            for i = 1, 6 do v = v * 256 + b:byte(i) end
            if v < limit then return (v % n) + 1 end
        end
    end
    return math.random(1, math.min(n, 2147483647))
end

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = rnd(i)
        t[i], t[j] = t[j], t[i]
    end
end

----------------------------------------------------------------------------------------------
-- Generic tool screen: title bar, big result area, button rows.
----------------------------------------------------------------------------------------------
local ToolScreen = InputContainer:extend{
    title = "",
    big = "",
    small = nil,
    mono = false,
    rows = nil,
    on_back = nil,
}

function ToolScreen:init()
    local w, h = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = w, h = h }
    self.covers_fullscreen = true
    local titlebar = TitleBar:new{
        width = w, fullscreen = true, title = self.title, with_bottom_line = true,
        close_callback = self.on_back, show_parent = self,
    }
    local buttons = ButtonTable:new{
        width = w - Screen:scaleBySize(20), buttons = self.rows, zero_sep = true, show_parent = self,
    }
    local avail = h - titlebar:getSize().h - buttons:getSize().h - Screen:scaleBySize(30)
    local face = self.mono and Font:getFace("infont", 46) or Font:getFace("cfont", 60)
    local big = TextBoxWidget:new{
        text = self.big, face = face, width = w - Screen:scaleBySize(40), alignment = "center", bold = not self.mono,
    }
    local parts = VerticalGroup:new{ align = "center", big }
    if self.small and self.small ~= "" then
        parts[#parts + 1] = VerticalSpan:new{ width = Screen:scaleBySize(24) }
        parts[#parts + 1] = TextBoxWidget:new{
            text = self.small, face = Font:getFace("cfont", 26), width = w - Screen:scaleBySize(60),
            alignment = "center",
        }
    end
    local result = CenterContainer:new{ dimen = Geom:new{ w = w, h = avail }, parts }
    self[1] = FrameContainer:new{
        width = w, height = h, bordersize = 0, padding = 0, background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            align = "center",
            titlebar,
            result,
            VerticalSpan:new{ width = Screen:scaleBySize(10) },
            buttons,
        },
    }
end

local function btn(text, cb, extra)
    local b = { text = text, callback = cb, height = Screen:scaleBySize(70), font_size = 24, font_bold = true }
    if extra then for k, v in pairs(extra) do b[k] = v end end
    return b
end

H.register("random", function(on_close)
    local S = H.settings("random")
    local cur -- currently shown tool screen
    local hub

    -- tool = { title=, state=, build=function() return big, small, rows, mono end }
    local function present(tool)
        local ok, big, small, rows, mono = pcall(tool.build)
        if not ok then
            logger.err("random build:", big)
            H.info("Error: " .. tostring(big))
            return
        end
        local w = ToolScreen:new{
            title = tool.title, big = big, small = small, rows = rows, mono = mono,
            on_back = function()
                if cur then UIManager:close(cur); cur = nil end
                UIManager:setDirty("all", "ui")
            end,
        }
        local old = cur
        cur = w
        UIManager:show(w)
        if old then UIManager:close(old) end
        UIManager:setDirty(w, "ui")
    end
    local function act(tool, fn)
        return function()
            local ok, err = pcall(fn)
            if not ok then logger.err("random action:", err); H.info("Error: " .. tostring(err)) end
            present(tool)
        end
    end

    ------------------------------------------------------------------------------------------
    -- Dice
    ------------------------------------------------------------------------------------------
    local dice = { title = "Dice roller", n = 2, sides = 6, mod = 0, result = nil, history = {} }
    local function roll()
        local rolls, total = {}, 0
        for i = 1, dice.n do rolls[i] = rnd(dice.sides); total = total + rolls[i] end
        total = total + dice.mod
        local expr = string.format("%dd%d", dice.n, dice.sides)
        if dice.mod ~= 0 then expr = expr .. string.format("%+d", dice.mod) end
        dice.result = { expr = expr, rolls = rolls, total = total }
        table.insert(dice.history, 1, expr .. " = " .. total)
        while #dice.history > 6 do table.remove(dice.history) end
    end
    dice.build = function()
        local big, small
        if dice.result then
            big = tostring(dice.result.total)
            local parts = {}
            for _i, r in ipairs(dice.result.rolls) do parts[#parts + 1] = tostring(r) end
            small = dice.result.expr .. ":  " .. table.concat(parts, " + ")
            if #dice.result.rolls > 20 then small = dice.result.expr .. ": (" .. #dice.result.rolls .. " dice)" end
            if dice.mod ~= 0 then small = small .. string.format(" %+d", dice.mod) end
            if #dice.history > 1 then
                small = small .. "\n\nEarlier: " .. table.concat(dice.history, ",  ", 2)
            end
        else
            big = string.format("%dd%d", dice.n, dice.sides)
            small = "Tap a die to roll it, or Roll."
        end
        local function d(s)
            return btn("d" .. s, act(dice, function() dice.sides = s; roll() end))
        end
        local rows = {
            { d(4), d(6), d(8), d(10) },
            { d(12), d(20), d(100),
                btn("Custom...", function()
                    H.input("Custom roll", "e.g. 3d8+2", function(t)
                        t = H.trim(t):lower():gsub("%s", "")
                        local n, s, m = t:match("^(%d*)d(%d+)([%+%-]?%d*)$")
                        n = (n == "" or n == nil) and 1 or tonumber(n)
                        s = tonumber(s)
                        m = tonumber(m ~= "" and m or 0) or 0
                        if not s or s < 1 or s > 1000000 or n < 1 or n > 100 then
                            H.info("Use the form NdM or NdM+K (N up to 100).")
                            return
                        end
                        dice.n, dice.sides, dice.mod = n, s, m
                        roll()
                        present(dice)
                    end, string.format("%dd%d", dice.n, dice.sides))
                end) },
            { btn("- die", act(dice, function() dice.n = math.max(1, dice.n - 1) end)),
                btn(dice.n .. (dice.n == 1 and " die" or " dice") .. " of d" .. dice.sides, nil, { enabled = false }),
                btn("+ die", act(dice, function() dice.n = math.min(100, dice.n + 1) end)) },
            { btn("ROLL  " .. dice.n .. "d" .. dice.sides .. (dice.mod ~= 0 and string.format("%+d", dice.mod) or ""),
                act(dice, roll), { height = Screen:scaleBySize(100), font_size = 30 }) },
            { btn("Back", function() UIManager:close(cur); cur = nil; UIManager:setDirty("all", "ui") end) },
        }
        return big, small, rows
    end

    ------------------------------------------------------------------------------------------
    -- Coin
    ------------------------------------------------------------------------------------------
    local coin = { title = "Coin flip", heads = 0, tails = 0, last = nil }
    coin.build = function()
        local big = coin.last or "?"
        local small = string.format("Heads: %d    Tails: %d    Total: %d", coin.heads, coin.tails, coin.heads + coin.tails)
        local rows = {
            { btn("FLIP", act(coin, function()
                if rnd(2) == 1 then coin.last = "HEADS"; coin.heads = coin.heads + 1
                else coin.last = "TAILS"; coin.tails = coin.tails + 1 end
            end), { height = Screen:scaleBySize(110), font_size = 32 }) },
            { btn("Reset tally", act(coin, function() coin.heads, coin.tails, coin.last = 0, 0, nil end)),
                btn("Back", function() UIManager:close(cur); cur = nil; UIManager:setDirty("all", "ui") end) },
        }
        return big, small, rows
    end

    ------------------------------------------------------------------------------------------
    -- Random number
    ------------------------------------------------------------------------------------------
    local num = { title = "Random number", min = S:readSetting("num_min") or 1, max = S:readSetting("num_max") or 100,
        result = nil, count = 0 }
    local function genNumber()
        if num.min > num.max then num.min, num.max = num.max, num.min end
        local span = num.max - num.min + 1
        num.result = num.min + rnd(span) - 1
        num.count = num.count + 1
        S:saveSetting("num_min", num.min); S:saveSetting("num_max", num.max); S:flush()
    end
    local function askNum(label, key)
        H.input(label, "integer", function(t)
            local v = tonumber(H.trim(t))
            if not v or math.abs(v) > 1e12 then H.info("Please enter a whole number (|n| <= 1e12)."); return end
            num[key] = math.floor(v)
            num.result = nil
            present(num)
        end, tostring(num[key]), false)
    end
    num.build = function()
        local big = num.result and string.format("%d", num.result) or "?"
        local small = string.format("Range: %d to %d  (inclusive)", num.min, num.max)
        local function preset(a, b)
            return btn(a .. "-" .. b, act(num, function() num.min, num.max = a, b; genNumber() end))
        end
        local rows = {
            { btn("Min: " .. num.min, function() askNum("Minimum", "min") end),
                btn("Max: " .. num.max, function() askNum("Maximum", "max") end) },
            { preset(1, 10), preset(1, 100), preset(1, 1000), preset(0, 9) },
            { btn("GENERATE", act(num, genNumber), { height = Screen:scaleBySize(100), font_size = 30 }) },
            { btn("Back", function() UIManager:close(cur); cur = nil; UIManager:setDirty("all", "ui") end) },
        }
        return big, small, rows
    end

    ------------------------------------------------------------------------------------------
    -- Password
    ------------------------------------------------------------------------------------------
    local pw = { title = "Password generator", len = S:readSetting("pw_len") or 16,
        lower = S:readSetting("pw_lower") ~= false, upper = S:readSetting("pw_upper") ~= false,
        digits = S:readSetting("pw_digits") ~= false, symbols = S:readSetting("pw_symbols") == true,
        noamb = S:readSetting("pw_noamb") == true, result = nil }
    local function savePw()
        S:saveSetting("pw_len", pw.len); S:saveSetting("pw_lower", pw.lower); S:saveSetting("pw_upper", pw.upper)
        S:saveSetting("pw_digits", pw.digits); S:saveSetting("pw_symbols", pw.symbols)
        S:saveSetting("pw_noamb", pw.noamb); S:flush()
    end
    local function genPassword()
        local sets = {}
        local function strip(s) return pw.noamb and s:gsub("[Il1O0o|`'\"]", "") or s end
        if pw.lower then sets[#sets + 1] = strip("abcdefghijklmnopqrstuvwxyz") end
        if pw.upper then sets[#sets + 1] = strip("ABCDEFGHIJKLMNOPQRSTUVWXYZ") end
        if pw.digits then sets[#sets + 1] = strip("0123456789") end
        if pw.symbols then sets[#sets + 1] = strip("!@#$%^&*()-_=+[]{};:,.<>?/~") end
        if #sets == 0 then pw.result = nil; pw.err = "Select at least one character set."; return end
        pw.err = nil
        local all = table.concat(sets)
        local chars = {}
        for _i, s in ipairs(sets) do -- at least one char of every chosen set
            local k = rnd(#s)
            chars[#chars + 1] = s:sub(k, k)
        end
        while #chars < pw.len do
            local k = rnd(#all)
            chars[#chars + 1] = all:sub(k, k)
        end
        while #chars > pw.len do table.remove(chars) end
        shuffle(chars)
        pw.result = table.concat(chars)
    end
    pw.build = function()
        local big, small
        if pw.result then
            local lines = {}
            for i = 1, #pw.result, 16 do lines[#lines + 1] = pw.result:sub(i, i + 15) end
            big = table.concat(lines, "\n")
            small = pw.len .. " characters"
        else
            big = pw.err or "Press GENERATE"
            small = nil
        end
        local function tog(label, key)
            return btn((pw[key] and "[x] " or "[ ] ") .. label, act(pw, function()
                pw[key] = not pw[key]; pw.result = nil; savePw()
            end))
        end
        local rows = {
            { btn("-", act(pw, function() pw.len = math.max(4, pw.len - 1); pw.result = nil; savePw() end),
                { width = Screen:scaleBySize(120) }),
                btn("Length: " .. pw.len, nil, { enabled = false }),
                btn("+", act(pw, function() pw.len = math.min(64, pw.len + 1); pw.result = nil; savePw() end),
                    { width = Screen:scaleBySize(120) }),
                btn("-4", act(pw, function() pw.len = math.max(4, pw.len - 4); pw.result = nil; savePw() end),
                    { width = Screen:scaleBySize(100) }),
                btn("+4", act(pw, function() pw.len = math.min(64, pw.len + 4); pw.result = nil; savePw() end),
                    { width = Screen:scaleBySize(100) }) },
            { tog("a-z", "lower"), tog("A-Z", "upper"), tog("0-9", "digits"), tog("!@#", "symbols") },
            { tog("avoid look-alikes (Il1O0)", "noamb") },
            { btn("GENERATE", act(pw, genPassword), { height = Screen:scaleBySize(100), font_size = 30 }) },
            { btn("Back", function() UIManager:close(cur); cur = nil; UIManager:setDirty("all", "ui") end) },
        }
        return big, small, rows, true
    end

    ------------------------------------------------------------------------------------------
    -- Decide for me
    ------------------------------------------------------------------------------------------
    local dec = { title = "Decide for me", options = S:readSetting("dec_options") or {}, result = nil }
    local function parseOptions(text)
        local opts = {}
        local sep = text:find("\n") and "\n" or ","
        for part in (text .. sep):gmatch("(.-)" .. sep) do
            part = H.trim(part)
            if part ~= "" then opts[#opts + 1] = part end
        end
        return opts
    end
    dec.build = function()
        local big, small
        if dec.result then
            big = dec.result
            small = "Options (" .. #dec.options .. "): " .. table.concat(dec.options, " / ")
        else
            big = (#dec.options == 0) and "Add some options" or "?"
            small = (#dec.options > 0) and ("Options (" .. #dec.options .. "): " .. table.concat(dec.options, " / ")) or
                "Tap Edit list and type options separated by commas or new lines."
        end
        local rows = {
            { btn("Edit list...", function()
                local InputDialog = require("ui/widget/inputdialog")
                local dlg
                dlg = InputDialog:new{
                    title = "Options (one per line, or comma separated)",
                    input = table.concat(dec.options, "\n"),
                    allow_newline = true,
                    fullscreen = true,
                    buttons = {{
                        { text = "Cancel", callback = function() UIManager:close(dlg) end },
                        { text = "Save", is_enter_default = false, callback = function()
                            dec.options = parseOptions(dlg:getInputText())
                            dec.result = nil
                            S:saveSetting("dec_options", dec.options); S:flush()
                            UIManager:close(dlg)
                            present(dec)
                        end },
                    }},
                }
                UIManager:show(dlg)
                dlg:onShowKeyboard()
            end) },
            { btn("DECIDE!", act(dec, function()
                if #dec.options == 0 then H.info("Add some options first."); return end
                dec.result = dec.options[rnd(#dec.options)]
            end), { height = Screen:scaleBySize(100), font_size = 30 }) },
            { btn("Back", function() UIManager:close(cur); cur = nil; UIManager:setDirty("all", "ui") end) },
        }
        return big, small, rows
    end

    ------------------------------------------------------------------------------------------
    local tools = {
        { "Dice roller", "NdM", dice },
        { "Coin flip", "heads / tails", coin },
        { "Random number", "min - max", num },
        { "Password generator", "length + charsets", pw },
        { "Decide for me", "pick from your list", dec },
    }
    local items = {}
    for _i, t in ipairs(tools) do
        items[#items + 1] = { text = t[1], mandatory = t[2], bold = true, callback = function() present(t[3]) end }
    end
    items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
    hub = H.menu{ title = "Random toolbox", items = items, on_close = on_close, per_page = 7, font_size = 30,
        mandatory_font_size = 22 }
end)

return WidgetContainer:extend{ name = "kt_random", is_doc_only = false }
