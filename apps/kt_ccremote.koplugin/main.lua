-- kobotools: Claude Code Remote. Talks to tools/cc-bridge.py on the PC (same Wi-Fi), which exposes the
-- Claude Code sessions living in tmux panes: screen text, typed messages, keys, new sessions.
-- Config: .kobotools/ccremote/bridge.txt (host=, port=, token=; written by `cc-bridge.py --kobo <mount>`),
-- imported into settings.lua on start, or entered in the app (Bridge settings).
local WidgetContainer = require("ui/widget/container/widgetcontainer")

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ccremote = function(on_close)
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
    local ButtonTable = require("ui/widget/buttontable")
    local ScrollTextWidget = require("ui/widget/scrolltextwidget")
    local InputDialog = require("ui/widget/inputdialog")
    local InfoMessage = require("ui/widget/infomessage")
    local ConfirmBox = require("ui/widget/confirmbox")
    local LuaSettings = require("luasettings")
    local logger = require("logger")

    local dir = KT.dataDir("ccremote")
    local st = LuaSettings:open(dir .. "/settings.lua")
    local cfg = st:readSetting("bridge") or { host = "", port = 8765, token = "" }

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

    -- ------------------------------------------------------------ screen view
    local W, H = Screen:getWidth(), Screen:getHeight()
    local font_size = st:readSetting("font_size") or 15
    local auto_on = st:readSetting("auto") ~= false

    local function openScreen(pane, on_back)
        local view = InputContainer:extend{}
        local v = view:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = H } }
        local text, state = "Loading…", ""
        local closed, paints, timer = false, 0, nil
        local title, stw, buttons, frame

        local function rebuild()
            local tb = TitleBar:new{
                width = W, fullscreen = true, title = pane.project or "Claude Code",
                subtitle = (pane.session or "") .. (state ~= "" and ("  ·  " .. state) or ""),
                close_callback = function() v:close() end,
            }
            title = tb
            local bh = buttons:getSize().h
            local th = H - tb:getHeight() - bh
            stw = ScrollTextWidget:new{
                text = text, face = Font:getFace("infont", font_size), width = W - Screen:scaleBySize(12),
                height = th, dialog = v, scroll_bar_width = Screen:scaleBySize(6),
                text_scroll_span = Screen:scaleBySize(6), justified = false,
            }
            stw:scrollToBottom()
            frame = FrameContainer:new{
                width = W, height = H, padding = 0, margin = 0, bordersize = 0, background = Blitbuffer.COLOR_WHITE,
                VerticalGroup:new{ align = "center", tb, stw, buttons },
            }
            v[1] = frame
        end
        local function paint(full)
            paints = paints + 1
            UIManager:setDirty(v, function() return (full or paints % 12 == 0) and "full" or "ui", v.dimen end)
        end
        local function apply(data)
            if not data then return end
            local changed = data.text ~= text or (data.state or "") ~= state
            text, state = data.text or "", data.state or ""
            if text == "" then text = "(empty screen)" end
            if changed then rebuild(); paint() end
        end
        local function fail(err) UIManager:show(InfoMessage:new{ text = tostring(err), timeout = 4 }) end
        local function refresh()
            local data, err = call("GET", "/api/screen?id=" .. K.urlencode(pane.id) .. "&lines=400")
            if data then apply(data) else fail(err) end
        end
        local function keys(list)
            local data, err = call("POST", "/api/keys", { id = pane.id, keys = list })
            if data then apply(data) else fail(err) end
        end
        local function send(s, enter)
            local data, err = call("POST", "/api/send", { id = pane.id, text = s, enter = enter })
            if data then apply(data) else fail(err) end
        end
        local function tick()
            timer = nil
            if closed or not auto_on then return end
            local data = call("GET", "/api/screen?id=" .. K.urlencode(pane.id) .. "&lines=400")
            if data and not closed then apply(data) end
            if not closed then
                -- faster while Claude works, slower when idle (e-ink: no sub-second timers)
                timer = tick
                UIManager:scheduleIn(state == "working" and 3 or 6, tick)
            end
        end
        local function startAuto()
            if timer then UIManager:unschedule(timer); timer = nil end
            if auto_on then timer = tick; UIManager:scheduleIn(3, tick) end
        end

        local function typeDialog(prefill)
            local dlg
            dlg = InputDialog:new{
                title = "Message to Claude", input = prefill or "", allow_newline = true,
                input_hint = "Type a prompt or /command", fullscreen = true, condensed = true,
                buttons = {{
                    { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
                    { text = "Type only", callback = function()
                        local s = dlg:getInputText(); UIManager:close(dlg); send(s, false)
                    end },
                    { text = "Send ⏎", is_enter_default = true, callback = function()
                        local s = dlg:getInputText(); UIManager:close(dlg); send(s, true)
                    end },
                }},
            }
            UIManager:show(dlg)
            dlg:onShowKeyboard()
        end
        local function more()
            local dlg
            local function item(t, f) return {{ text = t, callback = function() UIManager:close(dlg); f() end }} end
            local list = {
                item("Tab", function() keys({ "Tab" }) end),
                item("Ctrl-O (transcript / details)", function() keys({ "C-o" }) end),
                item("Esc Esc (rewind menu)", function() keys({ "Escape", "Escape" }) end),
                item("Space", function() keys({ "Space" }) end),
                item("Backspace", function() keys({ "BSpace" }) end),
                item("Clear input line (Ctrl-U)", function() keys({ "C-u" }) end),
                item("/compact", function() send("/compact", true) end),
                item("/clear", function() send("/clear", true) end),
                item("/cost  /usage", function() send("/usage", true) end),
                item("Text size " .. font_size .. " → smaller", function()
                    font_size = math.max(9, font_size - 1); st:saveSetting("font_size", font_size); rebuild(); paint(true)
                end),
                item("Text size " .. font_size .. " → bigger", function()
                    font_size = math.min(28, font_size + 1); st:saveSetting("font_size", font_size); rebuild(); paint(true)
                end),
            }
            if pane.socket == "kobo" then
                list[#list + 1] = item("Close this session…", function()
                    UIManager:show(ConfirmBox:new{ text = "End this Claude Code session on the PC?", ok_text = "End",
                        ok_callback = function()
                            local _, err = call("POST", "/api/kill", { id = pane.id })
                            if err then fail(err) else v:close() end
                        end })
                end)
            end
            dlg = require("ui/widget/buttondialog"):new{ title = "More keys", buttons = list }
            UIManager:show(dlg)
        end

        local function btn(t, f) return { text = t, callback = function() online(f) end } end
        buttons = ButtonTable:new{
            width = W - Screen:scaleBySize(8), sep_width = 0,
            buttons = {
                { btn("Type…", function() typeDialog() end), btn("Enter", function() keys({ "Enter" }) end),
                  btn("Esc", function() keys({ "Escape" }) end), btn("↑", function() keys({ "Up" }) end),
                  btn("↓", function() keys({ "Down" }) end) },
                { btn("1", function() keys({ "1" }) end), btn("2", function() keys({ "2" }) end),
                  btn("3", function() keys({ "3" }) end), btn("⇧Tab", function() keys({ "BTab" }) end),
                  btn("Ctrl-C", function() keys({ "C-c" }) end) },
                { btn("⟳ Refresh", function() refresh(); paint(true) end),
                  { text = auto_on and "Auto ✓" or "Auto ✗", callback = function()
                      auto_on = not auto_on; st:saveSetting("auto", auto_on); st:flush()
                      UIManager:show(InfoMessage:new{ text = auto_on and "Auto-refresh on" or "Auto-refresh off", timeout = 1 })
                      startAuto()
                  end },
                  btn("▲ Top", function() stw:scrollToRatio(0); paint() end),
                  btn("▼ End", function() stw:scrollToBottom(); paint() end),
                  btn("More…", more) },
            },
        }

        function v:close()
            closed = true
            if timer then UIManager:unschedule(timer); timer = nil end
            st:flush()
            UIManager:close(self, "full")
            if on_back then on_back() end
        end
        function v:onClose() self:close(); return true end
        rebuild()
        UIManager:show(v, "full")
        online(function() refresh(); startAuto() end)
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
    local function listItems(panes)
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
            local items = listItems(r and r.panes)
            if not r then
                table.insert(items, 1, { text = "⚠ " .. tostring(err):gsub("\n", " "), callback = function() K.info(err) end })
            elseif #(r.panes or {}) == 0 then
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

return WidgetContainer:extend{ name = "kt_ccremote", is_doc_only = false }
