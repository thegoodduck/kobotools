-- kobotools: Claude Code Remote. Talks to tools/cc-bridge.py on the PC (same Wi-Fi), which exposes the
-- Claude Code sessions living in tmux panes: screen text, typed messages, keys, new sessions.
-- Config: .kobotools/ccremote/bridge.txt (host=, port=, token=; written by `cc-bridge.py --kobo <mount>`),
-- imported into settings.lua on start, or entered in the app (Bridge settings).
local WidgetContainer = require("ui/widget/container/widgetcontainer")

return function(on_close)
    local KT = package.loaded["kt_common"]
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local Device = require("device")
    local Screen = Device.screen
    local Font = require("ui/font")
    local Geom = require("ui/geometry")
    local Blitbuffer = require("ffi/blitbuffer")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local TitleBar = require("ui/widget/titlebar")
    local InputDialog = require("ui/widget/inputdialog")
    local InfoMessage = require("ui/widget/infomessage")
    local ConfirmBox = require("ui/widget/confirmbox")
    local LuaSettings = require("luasettings")
    local logger = require("logger")

    local dir = KT.dataDir("ccremote")
    local st = LuaSettings:open(dir .. "/settings.lua")
    local cfg = st:readSetting("bridge") or { host = "", port = 8765, token = "" }

    -- ------------------------------------------------------------ dark mode + evening warmth
    -- Dark mode = KOReader night mode (inverts the whole screen: menus, dialogs, keyboard). Our own
    -- colour drawing is pre-inverted (inv) so colours still show their real hue. Both are undone on exit.
    local dark = st:readSetting("dark") ~= false
    local was_night = Screen.night_mode and true or false
    local function setNight(on)
        if (Screen.night_mode and true or false) ~= on then Screen:toggleNightMode() end
    end
    setNight(dark)
    local powerd = Device:getPowerDevice()
    local old_warmth
    local hour = tonumber(os.date("%H"))
    if Device:hasNaturalLight() and (hour >= 19 or hour < 8) then
        old_warmth = powerd.fl_warmth
        pcall(powerd.setWarmth, powerd, 100)
    end
    local real_close = on_close
    on_close = function()
        setNight(was_night)
        if old_warmth then pcall(powerd.setWarmth, powerd, old_warmth) end
        real_close()
    end

    -- ------------------------------------------------------------ config import
    local function importBridgeFile()
        local f = io.open(dir .. "/bridge.txt", "r")
        if not f then return false end
        local got = {}
        for line in f:lines() do
            local k, v = line:match("^%s*([%w_]+)%s*[=:]%s*(.-)%s*$")
            if k then got[k:lower()] = v end
        end
        f:close()
        if got.host and got.token then
            cfg = { host = got.host, port = tonumber(got.port) or 8765, token = got.token }
            st:saveSetting("bridge", cfg); st:flush()
            os.remove(dir .. "/bridge.txt")
            return true
        end
        return false
    end
    local imported = importBridgeFile()
    local function configured() return cfg.host ~= "" and cfg.token ~= "" end

    -- ------------------------------------------------------------ HTTP
    local function call(method, path, body)
        if not configured() then return nil, "Bridge not set up" end
        local ok, res, err = pcall(function()
            local http = require("socket.http")
            local ltn12 = require("ltn12")
            local socketutil = require("socketutil")
            local rapidjson = require("rapidjson")
            local sink = {}
            local hdrs = { ["Authorization"] = "Bearer " .. cfg.token, ["Accept-Encoding"] = "identity" }
            local req = { url = string.format("http://%s:%d%s", cfg.host, cfg.port, path), method = method,
                headers = hdrs, sink = ltn12.sink.table(sink) }
            if body then
                local s = rapidjson.encode(body)
                hdrs["Content-Type"] = "application/json"
                hdrs["Content-Length"] = tostring(#s)
                req.source = ltn12.source.string(s)
            end
            socketutil:set_timeout(4, 12)
            local r, code = http.request(req)
            socketutil:reset_timeout()
            if r == nil then return nil, "Can't reach the PC (" .. tostring(code) .. ").\nIs cc-bridge.py running?" end
            local okj, data = pcall(rapidjson.decode, table.concat(sink))
            if code == 401 then return nil, "The bridge refused the token. Run cc-bridge.py --kobo again." end
            if not okj or type(data) ~= "table" then return nil, "Bad reply (HTTP " .. tostring(code) .. ")" end
            if data.error then return nil, tostring(data.error) end
            return data
        end)
        if not ok then
            pcall(function() require("socketutil"):reset_timeout() end)
            logger.warn("ccremote:", res)
            return nil, tostring(res)
        end
        return res, err
    end
    local function online(fn)
        local okn, NetworkMgr = pcall(require, "ui/network/manager")
        if okn and NetworkMgr and NetworkMgr.runWhenOnline then NetworkMgr:runWhenOnline(fn) else fn() end
    end
    local function busy(text, fn)
        local msg = InfoMessage:new{ text = text }
        UIManager:show(msg); UIManager:forceRePaint()
        local a, b = fn()
        UIManager:close(msg)
        return a, b
    end

    -- ------------------------------------------------------------ terminal view
    -- The pane is drawn as a colour character grid into our own buffer. Each update repaints only
    -- the rows that changed, with a partial "ui" refresh of just those rows: no flashing. Typing goes
    -- straight into the session (on-screen keyboard -> tmux keys), there is no text box.
    local W, H = Screen:getWidth(), Screen:getHeight()
    local tpx = st:readSetting("term_px") or 24
    local auto_on = st:readSetting("auto") ~= false
    local RenderText = require("ui/rendertext")
    local VirtualKeyboard = require("ui/widget/virtualkeyboard")
    local GestureRange = require("ui/gesturerange")
    local isC8 = Blitbuffer.isColor8
    local WHITE, BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK

    local colcache = {}
    local function px(r, g, b)  -- colour as it should look -> colour to paint
        if dark then r, g, b = 255 - r, 255 - g, 255 - b end
        return K.rgb(math.floor(r), math.floor(g), math.floor(b))
    end
    local function lum(r, g, b) return 0.299 * r + 0.587 * g + 0.114 * b end
    local function hexrgb(h) return tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16) end
    -- terminal colours are made for dark screens: light text is darkened, dark backgrounds lightened (paper)
    local function fgColor(h, dim)
        if type(h) ~= "string" then return dim and px(0x70, 0x70, 0x70) or BLACK end
        local key = "f" .. h .. (dim and "d" or "")
        local c = colcache[key]
        if type(c) ~= "nil" then return c end
        local r, g, b = hexrgb(h)
        local L = lum(r, g, b)
        if dark then  -- dark screen: terminal colours as made, just keep them bright enough
            local target = dim and 120 or 165
            if L < target then local k = (255 - target) / math.max(255 - L, 1)
                r, g, b = 255 - (255 - r) * k, 255 - (255 - g) * k, 255 - (255 - b) * k end
        else
            local target = dim and 120 or 95
            if L > target then local k = target / L; r, g, b = r * k, g * k, b * k end
        end
        c = px(r, g, b); colcache[key] = c
        return c
    end
    local function bgColor(h)
        if type(h) ~= "string" then return nil end
        local key = "b" .. h
        local c = colcache[key]
        if type(c) ~= "nil" then return c end
        local r, g, b = hexrgb(h)
        if dark then
            local L = lum(r, g, b)
            if L > 90 then local k = 90 / L; r, g, b = r * k, g * k, b * k end
            c = px(r, g, b); colcache[key] = c
            return c
        end
        if lum(r, g, b) < 170 then  -- dark background -> pale tint of the same hue
            local mx = math.max(r, g, b, 1)
            local sat = (mx - math.min(r, g, b)) / mx
            local mix = sat > 0.3 and 0.3 or 0.12
            r, g, b = 255 - (255 - r) * mix, 255 - (255 - g) * mix, 255 - (255 - b) * mix
            if sat <= 0.3 then r, g, b = r - 20, g - 20, b - 20 end
        end
        c = K.rgb(math.floor(r), math.floor(g), math.floor(b)); colcache[key] = c
        return c
    end
    local function cp(ch)  -- first code point of a UTF-8 char
        local b1 = ch:byte(1)
        if b1 < 0x80 then return b1 end
        if b1 < 0xE0 then return (b1 - 0xC0) * 64 + (ch:byte(2) - 0x80) end
        if b1 < 0xF0 then return ((b1 - 0xE0) * 64 + (ch:byte(2) - 0x80)) * 64 + (ch:byte(3) - 0x80) end
        return (((b1 - 0xF0) * 64 + (ch:byte(2) - 0x80)) * 64 + (ch:byte(3) - 0x80)) * 64 + (ch:byte(4) - 0x80)
    end
    local UCHAR = "[%z\1-\127\194-\244][\128-\191]*"

    local function openScreen(pane, on_back)
        local v = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = H },
            -- the on-screen keyboard is the top widget while shown: let taps outside it reach us
            is_always_active = true }
        local started = false
        local cbb = Blitbuffer.new(W, H, K.bw and Blitbuffer.TYPE_BB8 or Blitbuffer.TYPE_BBRGB32)
        local closed, timer, flushing = false, nil, false
        local data = { rows = {}, rh = {}, state = "", hist = 0 }
        local hash, back, last_hist, last_input = "", 0, nil, 0
        local slot = {}          -- slot index -> signature last drawn there
        local queue = {}         -- pending keystrokes
        local kb, kb_h = nil, 0
        local face, adv, lh, base, cols, nrows
        local BAR = Screen:scaleBySize(80)
        local STRIP = Screen:scaleBySize(70)
        local PAD = Screen:scaleBySize(4)
        local term_y, term_h, strip_y

        local function metrics()
            face = Font:getFace("infont", K.fs(tpx))
            local g = RenderText:getGlyph(face, 77, false)
            adv = g.ax or g.advance or math.floor(tpx * 0.6)
            local fh, asc = face.ftsize:getHeightAndAscender()
            lh = math.ceil(fh) + 1
            base = math.ceil(asc)
            cols = math.floor((W - 2 * PAD) / adv)
        end
        local function layout()
            term_y = BAR
            strip_y = H - kb_h - STRIP
            term_h = strip_y - term_y
            nrows = math.max(1, math.floor(term_h / lh))
            slot = {}
        end
        metrics(); layout()

        -- ---------------------------------------------------- drawing
        local KEYS = {
            { "Esc", { k = "Escape" } }, { "⇧Tab", { k = "BTab" } }, { "Tab", { k = "Tab" } },
            { "↑", { k = "Up" } }, { "↓", { k = "Down" } }, { "⏎", { k = "Enter" } },
            { "^C", { k = "C-c" } }, { "1", { t = "1" } }, { "2", { t = "2" } }, { "3", { t = "3" } },
        }
        local ACCENT = dark and px(0x8A, 0x3C, 0x24) or K.rgb(0xC8, 0x60, 0x40)
        local BARFG = dark and px(0xF0, 0xE6, 0xDC) or WHITE
        local function barButtons()
            local bw = Screen:scaleBySize(96)
            local list = { { x = 0, w = bw, id = "close", label = "✕" } }
            local x = W
            for _, b in ipairs({ { "more", "⋯" }, { "kbd", kb and "⌨✓" or "⌨" }, { "redraw", "⟳" } }) do
                x = x - bw; list[#list + 1] = { x = x, w = bw, id = b[1], label = b[2] }
            end
            if back > 0 then x = x - bw * 2; list[#list + 1] = { x = x, w = bw * 2, id = "live", label = "▼ live" } end
            return list, x
        end
        local function drawBar()
            K.fill(cbb, 0, 0, W, BAR, ACCENT)
            local list, right = barButtons()
            for _, b in ipairs(list) do K.drawText(cbb, b.label, Screen:scaleBySize(30), b.x, 0, b.w, BAR, BARFG, true) end
            local st_txt = data.state ~= "" and ("  ·  " .. data.state) or ""
            if back > 0 then st_txt = st_txt .. "  ·  scrolled" end
            local t = (pane.project or "Claude Code") .. st_txt
            local x0 = Screen:scaleBySize(104)
            K.fill(cbb, x0, 0, right - x0, BAR, ACCENT)
            local tw = K.text(t, Screen:scaleBySize(19), BARFG, true)
            local s = tw:getSize()
            if s.w <= right - x0 - 8 then tw:paintTo(cbb, x0, math.floor((BAR - s.h) / 2))
            else K.drawText(cbb, pane.project or "Claude", Screen:scaleBySize(19), x0, 0, right - x0, BAR, BARFG, true) end
        end
        local function drawStrip()
            K.fill(cbb, 0, strip_y, W, STRIP, K.rgb(0xEE, 0xEE, 0xEE))
            local kw = W / #KEYS
            for i, k in ipairs(KEYS) do
                local x = math.floor((i - 1) * kw)
                K.rrect(cbb, x + 3, strip_y + 4, math.floor(kw) - 6, STRIP - 8, WHITE, 8)
                K.border(cbb, x + 3, strip_y + 4, math.floor(kw) - 6, STRIP - 8, 2, K.GRAY, 8)
                K.drawText(cbb, k[1], Screen:scaleBySize(22), x, strip_y, math.floor(kw), STRIP, BLACK, true)
            end
        end
        -- box drawing: L R U D arms (light lines; heavy/double drawn the same)
        local BOX = {
            [0x2500] = "LR", [0x2501] = "LR", [0x2550] = "LR", [0x2502] = "UD", [0x2503] = "UD", [0x2551] = "UD",
            [0x256D] = "RD", [0x250C] = "RD", [0x2554] = "RD", [0x256E] = "LD", [0x2510] = "LD", [0x2557] = "LD",
            [0x2570] = "RU", [0x2514] = "RU", [0x255A] = "RU", [0x256F] = "LU", [0x2518] = "LU", [0x255D] = "LU",
            [0x251C] = "UDR", [0x2524] = "UDL", [0x252C] = "LRD", [0x2534] = "LRU", [0x253C] = "LRUD",
            [0x2574] = "L", [0x2576] = "R", [0x2575] = "U", [0x2577] = "D",
        }
        local function boxAt(arms, x, y, color)
            local t = math.max(2, math.floor(adv / 7))
            local mx, my = x + math.floor((adv - t) / 2), y + math.floor((lh - t) / 2)
            if arms:find("L") then K.fill(cbb, x, my, mx - x + t, t, color) end
            if arms:find("R") then K.fill(cbb, mx, my, x + adv - mx, t, color) end
            if arms:find("U") then K.fill(cbb, mx, y, t, my - y + t, color) end
            if arms:find("D") then K.fill(cbb, mx, my, t, y + lh - my, color) end
        end
        local function glyphAt(ch, x, y, color, bold)
            local c = cp(ch)
            if BOX[c] then return boxAt(BOX[c], x, y, color) end
            local g = RenderText:getGlyph(face, c, bold)
            if not g then return end
            local gw, gh = g.bb:getWidth(), g.bb:getHeight()
            if isC8(color) then cbb:colorblitFrom(g.bb, x + g.l, y + base - g.t, 0, 0, gw, gh, color)
            else cbb:colorblitFromRGB32(g.bb, x + g.l, y + base - g.t, 0, 0, gw, gh, color) end
        end
        local function drawRow(i, row, curcol)
            local y = term_y + (i - 1) * lh
            K.fill(cbb, 0, y, W, lh, WHITE)
            for _, r in ipairs(row or {}) do
                local col, txt, fg, bg, fl = r[1], r[2], r[3], r[4], r[5] or 0
                local bold, rev, dim = fl % 2 == 1, math.floor(fl / 2) % 2 == 1, math.floor(fl / 4) % 2 == 1
                local fgc, bgc = fgColor(fg, dim), bgColor(bg)
                if rev then fgc, bgc = (type(bgc) == "nil") and WHITE or bgc, (fg == nil) and BLACK or fgColor(fg) end
                local n, chars = 0, {}
                for ch in txt:gmatch(UCHAR) do n = n + 1; chars[n] = ch end
                local cw = (n == 1 and #txt > 2 and cp(txt) >= 0x1100 and cp(txt) ~= 0x2500) and 2 or 1
                if cw == 2 and cp(txt) < 0x2E80 then cw = 1 end
                local x0 = PAD + col * adv
                if type(bgc) ~= "nil" then K.fill(cbb, x0, y, n * cw * adv, lh, bgc) end
                for j, ch in ipairs(chars) do
                    if ch ~= " " then glyphAt(ch, x0 + (j - 1) * adv, y, fgc, bold) end
                end
            end
            if curcol then K.fill(cbb, PAD + curcol * adv, y + lh - 3, adv, 3, BLACK) end
        end
        local function firstRow() return math.max(1, #data.rows - nrows + 1) end
        -- repaint changed rows; returns the dirty y-range
        local function drawTerm(force)
            local y1, y2
            local f = firstRow()
            local cur = data.cur
            for i = 1, nrows do
                local ri = f + i - 1
                local curcol = (type(cur) == "table" and cur[1] + 1 == ri) and cur[2] or nil
                local sig = (data.rh[ri] or "-") .. (curcol and ("@" .. curcol) or "")
                if force or slot[i] ~= sig then
                    slot[i] = sig
                    drawRow(i, data.rows[ri], curcol)
                    local y = term_y + (i - 1) * lh
                    y1 = y1 and math.min(y1, y) or y
                    y2 = math.max(y2 or 0, y + lh)
                end
            end
            -- leftover strip under the last full row
            local rest = term_y + nrows * lh
            if force and rest < strip_y then K.fill(cbb, 0, rest, W, strip_y - rest, WHITE) end
            return y1, y2
        end
        local function paintAll(mode)
            drawBar(); drawTerm(true); drawStrip()
            UIManager:setDirty(v, function() return mode or "ui", Geom:new{ x = 0, y = 0, w = W, h = H - kb_h } end)
        end
        local bar_sig = ""
        local function update()
            local y1, y2 = drawTerm(false)
            local bs = data.state .. "|" .. back .. "|" .. (pane.project or "")
            if bs ~= bar_sig then
                bar_sig = bs; drawBar()
                y1 = 0; y2 = math.max(y2 or 0, BAR)
            end
            if y1 then
                UIManager:setDirty(v, function() return "ui", Geom:new{ x = 0, y = y1, w = W, h = y2 - y1 } end)
            end
        end
        function v:getSize() return Geom:new{ w = W, h = H } end
        function v:paintTo(bb, x, y)
            self.dimen.x, self.dimen.y = x, y
            bb:blitFrom(cbb, x, y, 0, 0, W, H)
        end

        -- ---------------------------------------------------- data
        local fails = 0
        local fetch
        local function apply(d)
            if not d then return end
            fails = 0
            data.alt, data.hist = d.alt, d.hist
            if d.hist then
                -- keep the scroll position: new output pushes lines into history, so move back with it
                -- and fetch again at the anchored offset (this reply was cut at the old offset)
                local grew = (back > 0 and last_hist and d.hist > last_hist) and (d.hist - last_hist) or 0
                last_hist = d.hist
                if grew > 0 then
                    back = back + grew; hash = ""
                    UIManager:nextTick(function() if not closed then fetch(true) end end)
                    return
                end
            end
            if d.same then
                if (d.state or "") ~= data.state then data.state = d.state or ""; update() end
                return
            end
            hash = d.hash or ""
            data.rows, data.rh, data.cur, data.state = d.rows or {}, d.rh or {}, d.cur, d.state or ""
            if d.back and d.back < back then back = d.back end  -- history got shorter (e.g. /clear)
            update()
        end
        local function gridURL(since)
            return "/api/grid?id=" .. K.urlencode(pane.id) .. "&cols=" .. cols .. "&back=" .. back ..
                (since and ("&since=" .. since) or "")
        end
        function fetch(quiet)
            local d, err = call("GET", gridURL(hash))
            if d then apply(d)
            else
                fails = fails + 1
                if not quiet or fails == 3 then UIManager:show(InfoMessage:new{ text = tostring(err), timeout = 3 }) end
            end
        end
        -- Live: the bridge keeps one connection open and pushes each change (GET /api/stream). The
        -- socket is read without blocking, so the app stays responsive. Polling (below) is only the
        -- fallback for a bridge that is too old to know /api/stream.
        local sock, sbuf, shead, sframe, srx, stick
        local no_stream, sretry = false, 0
        local streamOpen, schedule
        local function streamClose()
            if stick then UIManager:unschedule(stick); stick = nil end
            if sock then pcall(sock.close, sock); sock = nil end
        end
        local function streamLost(why)
            streamClose()
            if closed or not auto_on then return end
            sretry = sretry + 1
            if sretry == 3 then UIManager:show(InfoMessage:new{ text = "Lost the PC (" .. tostring(why) .. "). Still trying…", timeout = 3 }) end
            if sretry >= 2 and data.state ~= "reconnecting" then data.state = "reconnecting"; update() end
            stick = function() stick = nil; streamOpen() end
            UIManager:scheduleIn(math.min(15, sretry * 2), stick)
        end
        local function streamFrame(line)
            local okj, d = pcall(require("rapidjson").decode, line)
            if not okj or type(d) ~= "table" then return false, "bad data" end
            if d.error then return false, tostring(d.error) end
            sretry = 0
            data.alt, data.hist = d.alt, d.hist
            back = d.back or back
            data.state = d.state or ""
            if not d.same then
                local rows = d.rows or {}
                for i, h in ipairs(d.rh or {}) do
                    if rows[i] == 0 then rows[i] = sframe[h] or {} end
                end
                sframe = {}
                for i, h in ipairs(d.rh or {}) do sframe[h] = rows[i] end
                data.rows, data.rh, data.cur, hash = rows, d.rh or {}, d.cur, d.hash or ""
            end
            return true, nil
        end
        local function streamRead()
            stick = nil
            if closed or not sock then return end
            local got, gone = false, nil
            for _ = 1, 32 do
                local s, err, part = sock:receive(16384)
                s = s or part
                if s and #s > 0 then sbuf = sbuf .. s; got = true end
                if err == "timeout" then break elseif err then gone = err; break end
            end
            if got then srx = os.time() end
            if not shead then
                local _, e = sbuf:find("\r\n\r\n", 1, true)
                if e then
                    local code = tonumber(sbuf:match("^HTTP/%d%.%d (%d+)")) or 0
                    if code ~= 200 then
                        streamClose()
                        if code == 401 then
                            K.info("The bridge refused the token. Run cc-bridge.py --kobo again."); return
                        end
                        no_stream = true  -- an older cc-bridge.py: poll it
                        return schedule(0.1)
                    end
                    shead = true; sbuf = sbuf:sub(e + 1)
                end
            end
            if shead then
                local fresh = false
                while true do
                    local nl = sbuf:find("\n", 1, true)
                    if not nl then break end
                    local line = sbuf:sub(1, nl - 1); sbuf = sbuf:sub(nl + 1)
                    if #line > 1 then
                        local okf, err = streamFrame(line)
                        if not okf then return streamLost(err) end
                        fresh = true
                    end
                end
                if fresh then update() end  -- once: frames that piled up during a repaint are skipped over
            end
            if gone then return streamLost(gone) end
            if os.time() - srx > 25 then return streamLost("no answer") end
            stick = streamRead
            UIManager:scheduleIn(0.1, stick)
        end
        function streamOpen()
            streamClose()
            if closed or not auto_on or no_stream then return end
            local s = require("socket").tcp()
            s:settimeout(4)
            local okc, err = s:connect(cfg.host, cfg.port)
            if okc then
                okc, err = s:send("GET /api/stream?id=" .. K.urlencode(pane.id) .. "&cols=" .. cols .. "&rows=" .. nrows ..
                    "&back=" .. back .. " HTTP/1.0\r\nHost: " .. cfg.host .. "\r\nAuthorization: Bearer " .. cfg.token .. "\r\n\r\n")
            end
            if not okc then pcall(s.close, s); return streamLost(err) end
            s:settimeout(0)
            sock, sbuf, shead, sframe, srx = s, "", false, {}, os.time()
            stick = streamRead
            UIManager:scheduleIn(0.05, stick)
        end
        local function live() return auto_on and not no_stream end
        local function schedule_poll(secs)
            if timer then UIManager:unschedule(timer) end
            timer = function()
                timer = nil
                if closed then return end
                if auto_on and no_stream then
                    fetch(true)
                    local busy_now = data.state == "working" or os.time() - last_input < 15
                    schedule(busy_now and 2 or (fails > 0 and 10 or 4))
                end
            end
            UIManager:scheduleIn(secs, timer)
        end
        schedule = schedule_poll
        -- the size, the scroll position or everything changed: get the screen again
        local function restream()
            if live() then streamOpen() else hash = ""; fetch() end
        end

        -- typing: keystrokes are queued for a moment and sent together
        local function flush()
            if closed or #queue == 0 or flushing then return end
            flushing = true
            local seq = {}
            for _, it in ipairs(queue) do
                local last = seq[#seq]
                if it.t and last and last.t then last.t = last.t .. it.t else seq[#seq + 1] = { t = it.t, k = it.k, n = it.n } end
            end
            queue = {}
            local was_back = back
            back = 0
            local quiet = live() and sock ~= nil
            local d, err = call("POST", "/api/input", { id = pane.id, seq = seq, cols = cols, quiet = quiet or nil })
            flushing = false
            if quiet and d and d.ok then
                if was_back > 0 then streamOpen() end
                return
            end
            if d then hash = ""; apply(d) else UIManager:show(InfoMessage:new{ text = tostring(err), timeout = 3 }) end
            last_input = os.time()
            schedule(1)
        end
        local function push(it)
            queue[#queue + 1] = it
            UIManager:unschedule(flush)
            UIManager:scheduleIn(0.2, flush)
        end
        local function key(k) push({ k = k }) end

        local proxy = {
            addChars = function(_, s) if s == "\n" then key("Enter") else push({ t = s }) end end,
            delChar = function() key("BSpace") end,
            delWord = function() key("C-w") end,
            delToStartOfLine = function() key("C-u") end,
            leftChar = function() key("Left") end, rightChar = function() key("Right") end,
            upLine = function() key("Up") end, downLine = function() key("Down") end,
            goToStartOfLine = function() key("C-a") end, goToEndOfLine = function() key("C-e") end,
            scrollUp = function() key("PageUp") end, scrollDown = function() key("PageDown") end,
        }
        local function toggleKbd()
            if kb then
                UIManager:close(kb); kb = nil; kb_h = 0
            else
                kb = VirtualKeyboard:new{ inputbox = proxy, keyboard_layer = 2, width = W }
                kb_h = kb.height or kb:getSize().h
                UIManager:show(kb)
            end
            st:saveSetting("kbd", kb ~= nil)
            layout(); paintAll()
            if started then restream() end  -- fewer / more rows: the PC side follows
        end

        local function rescroll(delta)
            -- fullscreen apps (Claude Code's fullscreen TUI) keep no tmux scrollback: let the app scroll
            -- itself (any history there is from the shell before it started)
            if data.alt then
                push({ k = delta > 0 and "WheelUp" or "WheelDown", n = math.max(1, math.floor(math.abs(delta) / 3 + 0.5)) })
                return
            end
            local nb = math.max(0, back + delta)
            if nb == back then return end
            back = math.min(nb, math.max(data.hist or 0, back)); hash = ""
            restream()
        end

        local function more()
            local dlg
            local function item(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
            local function cmd(c) return function() push({ t = c }); key("Enter") end end
            local list = {
                item("Ctrl-O (transcript / details)", function() key("C-o") end),
                item("Esc Esc (rewind menu)", function() key("Escape"); key("Escape") end),
                item("Ctrl-R (history search)", function() key("C-r") end),
                item("/compact", cmd("/compact")), item("/clear", cmd("/clear")), item("/usage", cmd("/usage")),
                item("Text size " .. tpx .. " → smaller", function()
                    tpx = math.max(14, tpx - 2); st:saveSetting("term_px", tpx); metrics(); layout(); hash = ""; paintAll(); restream()
                end),
                item("Text size " .. tpx .. " → bigger", function()
                    tpx = math.min(44, tpx + 2); st:saveSetting("term_px", tpx); metrics(); layout(); hash = ""; paintAll(); restream()
                end),
                item(dark and "Dark mode: on ✓" or "Dark mode: off", function()
                    st:saveSetting("dark", not dark); st:flush()
                    K.info("Dark mode " .. (dark and "off" or "on") .. " from the next time you open the app.", 3)
                end),
                item(auto_on and "Live: on ✓" or "Live: off", function()
                    auto_on = not auto_on; st:saveSetting("auto", auto_on); st:flush()
                    if auto_on then no_stream = false; restream() else streamClose(); schedule(1) end
                end),
            }
            if pane.socket == "kobo" then
                list[#list + 1] = item("Close this session…", function()
                    UIManager:show(ConfirmBox:new{ text = "End this Claude Code session on the PC?", ok_text = "End",
                        ok_callback = function()
                            local _, err = call("POST", "/api/kill", { id = pane.id })
                            if err then K.info(err) else v:close() end
                        end })
                end)
            end
            dlg = require("ui/widget/buttondialog"):new{ title = "Claude Code", buttons = list }
            UIManager:show(dlg)
        end

        -- ---------------------------------------------------- gestures
        local function full() return v.dimen end
        v.ges_events = {
            Tap = { GestureRange:new{ ges = "tap", range = full } },
            Swipe = { GestureRange:new{ ges = "swipe", range = full } },
            -- a drag slower than 0.9 s is a pan, not a swipe: it has to scroll too
            Pan = { GestureRange:new{ ges = "pan", range = full } },
            PanRelease = { GestureRange:new{ ges = "pan_release", range = full } },
            HoldPan = { GestureRange:new{ ges = "hold_pan", range = full } },
            HoldRelease = { GestureRange:new{ ges = "hold_release", range = full } },
        }
        -- finger moved from y0 to y1: down = older lines. A quick swipe goes about a page.
        local pan_y0, pan_y1
        local function dragged(y0, y1, page)
            if y0 < term_y or y0 > strip_y then return end
            local d = y1 - y0
            if math.abs(d) < lh then return end
            local n = math.max(1, math.floor(math.abs(d) / lh + 0.5))
            if page then n = math.max(n, math.floor(nrows * 0.7)) end
            online(function() rescroll(d > 0 and n or -n) end)
        end
        function v:onTap(_, ges)
            local x, y = ges.pos.x, ges.pos.y
            if y < BAR + Screen:scaleBySize(12) then
                local list = barButtons()
                for _, b in ipairs(list) do
                    if x >= b.x and x < b.x + b.w then
                        if b.id == "close" then self:close()
                        elseif b.id == "kbd" then toggleKbd()
                        elseif b.id == "more" then more()
                        elseif b.id == "live" then back = 0; hash = ""; online(restream)
                        elseif b.id == "redraw" then hash = ""; no_stream = false; paintAll("full"); online(restream) end
                        return true
                    end
                end
            elseif y >= strip_y and y < strip_y + STRIP then
                local i = math.floor(x / (W / #KEYS)) + 1
                local k = KEYS[i]
                if k then push({ t = k[2].t, k = k[2].k }) end
            end
            return true
        end
        function v:onSwipe(_, ges)
            pan_y0 = nil
            local dir, dist = ges.direction or "", ges.distance or 0
            local y1 = ges.end_pos and ges.end_pos.y
                or ges.pos.y + (dir:find("^south") and dist or (dir:find("^north") and -dist or 0))
            if dir ~= "east" and dir ~= "west" then dragged(ges.pos.y, y1, true) end
            return true
        end
        function v:onPan(_, ges)
            local rel = ges.relative and ges.relative.y or 0
            pan_y0 = ges.start_pos and ges.start_pos.y or ges.pos.y - rel
            pan_y1 = ges.pos.y
            return true
        end
        function v:onPanRelease()
            if pan_y0 then dragged(pan_y0, pan_y1, false) end
            pan_y0 = nil
            return true
        end
        v.onHoldPan, v.onHoldRelease = v.onPan, v.onPanRelease

        function v:close()
            closed = true
            streamClose()
            if timer then UIManager:unschedule(timer); timer = nil end
            UIManager:unschedule(flush)
            if kb then UIManager:close(kb); kb = nil end
            st:flush()
            UIManager:close(self)
            pcall(function() cbb:free() end)
            if on_back then on_back() end
        end
        function v:onClose() self:close(); return true end

        paintAll()
        UIManager:show(v, "ui")
        if st:readSetting("kbd") then toggleKbd() end
        started = true
        online(function() if live() then streamOpen() else fetch() end end)
        return v
    end

    -- ------------------------------------------------------------ settings
    local function editSettings(after)
        local dlg
        dlg = require("ui/widget/multiinputdialog"):new{
            title = "PC bridge (cc-bridge.py)",
            fields = {
                { description = "PC address", text = cfg.host, hint = "192.168.x.x" },
                { description = "Port", text = tostring(cfg.port or 8765), input_type = "number" },
                { description = "Token (cc-bridge.py --show-config)", text = cfg.token, hint = "token" },
            },
            buttons = {{
                { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                { text = "Save", callback = function()
                    local f = dlg:getFields()
                    cfg = { host = (f[1] or ""):gsub("%s", ""), port = tonumber(f[2]) or 8765, token = (f[3] or ""):gsub("%s", "") }
                    st:saveSetting("bridge", cfg); st:flush()
                    UIManager:close(dlg)
                    if after then after() end
                end },
            }},
        }
        UIManager:show(dlg)
        dlg:onShowKeyboard()
    end

    -- ------------------------------------------------------------ new session
    local MODES = {
        { "default", "Ask before edits and commands" },
        { "acceptEdits", "Auto-accept file edits" },
        { "plan", "Plan mode (read-only)" },
        { "auto", "Auto mode" },
    }
    local list_menu, showList
    local function startSession(cwd)
        local mitems = {}
        local mmenu
        for _, m in ipairs(MODES) do
            mitems[#mitems + 1] = { text = m[2], mandatory = m[1], callback = function()
                local dlg
                dlg = InputDialog:new{
                    title = "First message (optional)", input = "", allow_newline = true, fullscreen = true, condensed = true,
                    buttons = {{
                        { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                        { text = "Continue last chat", callback = function()
                            UIManager:close(dlg)
                            online(function()
                                local r, err = busy("Starting Claude Code…", function()
                                    return call("POST", "/api/new", { cwd = cwd, mode = m[1], ["continue"] = true })
                                end)
                                if not r then return K.info(err) end
                                UIManager:close(mmenu)
                                openScreen({ id = r.id, session = r.session, socket = "kobo",
                                    project = cwd:match("([^/]+)/?$") }, showList)
                            end)
                        end },
                        { text = "Start", is_enter_default = true, callback = function()
                            local p = dlg:getInputText(); UIManager:close(dlg)
                            online(function()
                                local r, err = busy("Starting Claude Code…", function()
                                    return call("POST", "/api/new", { cwd = cwd, mode = m[1], prompt = p })
                                end)
                                if not r then return K.info(err) end
                                UIManager:close(mmenu)
                                openScreen({ id = r.id, session = r.session, socket = "kobo",
                                    project = cwd:match("([^/]+)/?$") }, showList)
                            end)
                        end },
                    }},
                }
                UIManager:show(dlg); dlg:onShowKeyboard()
            end }
        end
        mmenu = K.menu{ title = "Permission mode", items = mitems }
    end
    local function newSession()
        online(function()
            local r, err = busy("Loading projects…", function() return call("GET", "/api/projects") end)
            if not r then return K.info(err) end
            local items = {}
            local pm
            items[1] = { text = "Other folder…", callback = function()
                local dlg
                dlg = InputDialog:new{ title = "Folder on the PC", input = "~/", buttons = {{
                    { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                    { text = "OK", is_enter_default = true, callback = function()
                        local p = dlg:getInputText(); UIManager:close(dlg); UIManager:close(pm); startSession(p)
                    end },
                }} }
                UIManager:show(dlg); dlg:onShowKeyboard()
            end }
            for _, p in ipairs(r.projects or {}) do
                items[#items + 1] = { text = p.name, mandatory = os.date("%d %b", p.time or 0),
                    callback = function() UIManager:close(pm); startSession(p.cwd) end }
            end
            pm = K.menu{ title = "New session in…", items = items }
        end)
    end

    -- ------------------------------------------------------------ session list
    local function takeOver(l)
        UIManager:show(ConfirmBox:new{
            text = "Move \"" .. (l.name ~= "" and l.name or l.project) .. "\" into tmux so the Kobo can drive it?\n\n"
                .. "It stops in its terminal tab on the PC and continues here (same conversation)."
                .. (l.status ~= "idle" and l.status ~= "" and ("\n\nClaude is " .. l.status .. " right now: that work is interrupted.") or ""),
            ok_text = "Move",
            ok_callback = function()
                online(function()
                    local r, err = busy("Moving the session…", function() return call("POST", "/api/takeover", { pid = l.pid }) end)
                    if not r then return K.info(err) end
                    if list_menu then UIManager:close(list_menu); list_menu = nil end
                    openScreen({ id = r.id, session = r.session, socket = "kobo", project = l.project }, showList)
                end)
            end,
        })
    end
    local function listItems(panes, loose)
        local items = {
            { text = "＋ New session…", callback = newSession },
        }
        for _, p in ipairs(panes or {}) do
            items[#items + 1] = {
                text = p.project .. "  —  " .. p.session,
                mandatory = p.socket == "kobo" and "kobo" or (p.attached and "live" or "detached"),
                callback = function() UIManager:close(list_menu); list_menu = nil; openScreen(p, showList) end,
            }
        end
        for _, l in ipairs(loose or {}) do
            items[#items + 1] = {
                text = "⇪ " .. l.project .. "  —  " .. (l.name ~= "" and l.name or "terminal tab"),
                mandatory = "in a tab", callback = function() takeOver(l) end,
            }
        end
        items[#items + 1] = { text = "⟳ Refresh", callback = function() showList() end }
        items[#items + 1] = { text = "⚙ Bridge settings", mandatory = configured() and cfg.host or "not set",
            callback = function() editSettings(showList) end }
        return items
    end
    function showList()
        if not configured() then
            local items = {
                { text = "⚙ Set up the PC bridge…", callback = function() editSettings(showList) end },
                { text = "How to set up", callback = function()
                    K.viewer("Claude Code Remote", table.concat({
                        "On the PC (in the kobotools folder):",
                        "",
                        "  python3 tools/cc-bridge.py --kobo /run/media/$USER/KOBOeReader",
                        "      (writes the address + token to the Kobo; or note them with --show-config)",
                        "  python3 tools/cc-bridge.py",
                        "      (keep it running; port 8765)",
                        "",
                        "Your Claude Code sessions must run inside tmux (nodeterm does this).",
                        "The Kobo and the PC must be on the same Wi-Fi.",
                        "Anyone with the token can type into your sessions: keep it secret.",
                    }, "\n"), { mono = true, font_size = 18 })
                end },
            }
            if list_menu then K.refill(list_menu, "Claude Code", items)
            else list_menu = K.menu{ title = "Claude Code", items = items, on_close = on_close } end
            return
        end
        online(function()
            local r, err = busy("Asking the PC…", function() return call("GET", "/api/panes") end)
            local items = listItems(r and r.panes, r and r.loose)
            if not r then
                table.insert(items, 1, { text = "⚠ " .. tostring(err):gsub("\n", " "), callback = function() K.info(err) end })
            elseif #(r.panes or {}) == 0 and #(r.loose or {}) == 0 then
                table.insert(items, 2, { text = "(no Claude Code session in tmux right now)" })
            end
            local title = "Claude Code" .. (r and #(r.panes or {}) > 0 and ("  ·  " .. #r.panes) or "")
            if list_menu then K.refill(list_menu, title, items)
            else list_menu = K.menu{ title = title, items = items, on_close = function()
                list_menu = nil; on_close()
            end } end
        end)
    end

    showList()
    if imported then UIManager:show(InfoMessage:new{ text = "Bridge settings imported from bridge.txt", timeout = 3 }) end
end
