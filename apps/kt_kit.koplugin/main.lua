-- Shared UI kit for kobotools apps (module ktkit.lua). Not an app itself.
-- When KOReader runs as a Claude App (KT_APP set), it also colour-themes title bars
-- (menus, text viewers, dialogs) with the app category's colour.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local ok, K = pcall(require, "ktkit")
if ok then package.loaded["ktkit"] = K else logger.warn("kt_kit: ktkit failed:", K) end

local app = os.getenv("KT_APP")

-- How long an app takes to open on the Kobo: the session script stamps the launch (KT_LAUNCH_UP,
-- from /proc/uptime); here we note when KOReader's process started and when the app was opened.
-- The last 20 launches are kept in <data>/startup/state.lua (System info shows them).
if ok and app and app ~= "" and os.getenv("KT_LAUNCH_UP") then
    pcall(function()
        local function uptime()
            local f = io.open("/proc/uptime"); if not f then return end
            local v = tonumber(((f:read("*l") or ""):match("^(%S+)"))); f:close(); return v
        end
        local function procStart() -- field 22 of /proc/self/stat, in clock ticks (100 per second)
            local f = io.open("/proc/self/stat"); if not f then return end
            local line = f:read("*l") or ""; f:close()
            local i = 2
            for v in (line:match("%) (.*)$") or ""):gmatch("%S+") do
                i = i + 1
                if i == 22 then return tonumber(v) and tonumber(v) / 100 end
            end
        end
        local t_kit = uptime()
        _G.KT_STARTUP_HOOK = function(name)
            local t0, now, ps = tonumber(os.getenv("KT_LAUNCH_UP")), uptime(), procStart()
            if not (t0 and now) or now < t0 or now - t0 > 600 then return end
            local st = K.settings("startup")
            local log = st:readSetting("log") or {}
            table.insert(log, 1, { app = name, t = os.time(), total = now - t0,
                shell = ps and ps >= t0 and (ps - t0) or nil, init = ps and (now - ps) or nil,
                kit = ps and t_kit and (t_kit - ps) or nil })
            while #log > 20 do table.remove(log) end
            st:saveSetting("log", log); st:flush()
        end
    end)
end

if ok and app and app ~= "" then
    local okt, err = pcall(function()
        local cat
        local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$")
        if here then
            local okc, list = pcall(dofile, here .. "/../kt_apps.koplugin/apps.lua")
            if okc and type(list) == "table" then
                for _, a in ipairs(list) do if a.name == app then cat = a.cat end end
            end
        end
        local accent = K.CAT[cat or ""] or K.C.blue
        local tints = { Games = K.C.lred, Tools = K.C.lteal, Productivity = K.C.lblue, Network = K.C.lpurple, Creative = K.C.lorange }
        local tint = tints[cat or ""] or K.C.lblue
        K.theme = { cat = cat, accent = accent, tint = tint }
        local TitleBar = require("ui/widget/titlebar")
        local TextWidget = require("ui/widget/textwidget")
        local Screen = require("device").screen
        local orig = TitleBar.paintTo
        -- Full-width title bars (menus, lists, text viewers) get the same band as the apps' own headers:
        -- solid category colour, white bold title, icons on white tiles. Dialog title bars keep a light tint.
        local function tile(bb, ox, oy, btn)
            if not btn or not btn.width then return end
            local s = btn.width + 14
            local ix = ox + (btn.padding_left or 0) - 7
            local iy = oy + (btn.padding_top or 0) - 7
            K.rrect(bb, ix, iy, s, s, K.WHITE, math.floor(s / 5))
        end
        local Font = require("ui/font")
        local orig_tinit = TitleBar.init
        TitleBar.init = function(self, ...)
            -- a larger title on full-screen bars, closer to the apps' own 100 px header band
            if self.fullscreen and not self.title_face and not self.kt_plain then
                self.title_face = Font:getFace("tfont", 26)
                self.title_top_padding = self.title_top_padding or Screen:scaleBySize(14)
                self.button_padding = Screen:scaleBySize(17)
            end
            return orig_tinit(self, ...)
        end
        TitleBar.paintTo = function(self, bb, x, y)
            local sz = self:getSize()
            local band = (self.fullscreen or sz.w >= Screen:getWidth() - 2) and not self.kt_plain
                and self.title_widget and getmetatable(self.title_widget) == TextWidget
            pcall(function()
                -- the running app's own colour once it has shown its screen (K.useAccent), else the category's
                local accent, tint = K.theme.accent or accent, K.theme.tint or tint
                local fg = K.lum(accent) > 175 and K.BLACK or K.WHITE
                if band then
                    local h = self.titlebar_height or sz.h
                    K.fill(bb, x, y, sz.w, sz.h, K.WHITE)
                    K.fill(bb, x, y, sz.w, h, accent)
                    self.title_widget.fgcolor = fg
                    if self.subtitle_widget and getmetatable(self.subtitle_widget) == TextWidget then self.subtitle_widget.fgcolor = fg end
                    if self.left_button then tile(bb, x, y, self.left_button) end
                    if self.right_button then
                        local rs = self.right_button:getSize()
                        tile(bb, x + sz.w - rs.w, y, self.right_button)
                    end
                else
                    K.fill(bb, x, y, sz.w, sz.h, tint)
                    K.fill(bb, x, y + sz.h - 6, sz.w, 6, accent)
                end
            end)
            return orig(self, bb, x, y)
        end
        -- plain text buttons get the category tint (icon buttons and explicitly coloured ones are left alone)
        local Button = require("ui/widget/button")
        local orig_init = Button.init
        Button.init = function(self)
            if type(self.background) == "nil" and self.text and not self.icon and not self.kt_no_tint then
                self.background = K.theme.tint or tint
            end
            return orig_init(self)
        end
        -- Tap feedback on a coloured button: KOReader swaps the radius to Size.radius.button for the
        -- highlight and sets it to nil afterwards, so every tinted button came back with square corners
        -- after its first tap. Here the highlight keeps the button's own radius and undo restores it.
        -- (If the callback rebuilt the button, e.g. a relabel, the new frame is left alone.)
        local UIManager = require("ui/uimanager")
        local orig_do, orig_undo = Button._doFeedbackHighlight, Button._undoFeedbackHighlight
        Button._doFeedbackHighlight = function(self, ...)
            local f = self[1]
            if not (self.text and self.background and f and f.background and self.label_widget) then return orig_do(self, ...) end
            f.background = f.background:invert()
            self.label_widget.fgcolor = self.label_widget.fgcolor:invert()
            self.kt_hl = f
            UIManager:widgetRepaint(f, f.dimen.x, f.dimen.y)
            UIManager:setDirty(nil, "fast", f.dimen)
        end
        Button._undoFeedbackHighlight = function(self, is_translucent)
            local hl = self.kt_hl
            if not hl then return orig_undo(self, is_translucent) end
            self.kt_hl = nil
            local f = self[1]
            if f == hl then
                f.background = f.background:invert()
                self.label_widget.fgcolor = self.label_widget.fgcolor:invert()
            end
            if not f or not f.dimen then return end
            UIManager:widgetRepaint(f, f.dimen.x, f.dimen.y)
            if is_translucent then UIManager:setDirty(self.show_parent, "ui", f.dimen)
            else UIManager:setDirty(nil, self.enabled and "fast" or "ui", f.dimen) end
        end
    end)
    if not okt then logger.warn("kt_kit theme:", err) end
end

-- How to play: games without a rules screen of their own get a "?" in the top-left corner of their
-- title band (texts in ktrules.lua, keyed by app name). The registry is wrapped so we know which app
-- is running, even when one app opens another (Find an App) in the same session.
-- Close: the first games (their own copy of an older toolkit: a K.root without a close tile, or a canvas
-- Game with :header/:bottomBar) only had "Exit" in their bottom row; they get the same ✕ tile as every
-- other app, top right of the title band.
if ok then
    local okr, err = pcall(function()
        local RULES = require("ktrules")
        local reg = rawget(_G, "KT_APPS") or {}
        _G.KT_APPS = reg
        local function wrap(name, fn) return function(...)
            _G.KT_CURRENT = name
            local hook = rawget(_G, "KT_STARTUP_HOOK")
            if hook then _G.KT_STARTUP_HOOK = nil; pcall(hook, name) end
            return fn(...)
        end end
        for k, f in pairs(reg) do if type(f) == "function" then reg[k] = wrap(k, f) end end
        setmetatable(reg, { __newindex = function(t, k, v)
            if type(v) == "function" then v = wrap(k, v) end
            rawset(t, k, v)
        end })
        local UIManager = require("ui/uimanager")
        local Screen = require("device").screen
        -- how to close w if it has no ✕ of its own (nil = it has one, or isn't a game screen)
        local function closer(w)
            if w.kt_has_x then return end
            if w.name == "kt_game" and type(w.exit) == "function" then return function() w:exit() end end
            if type(w.name) == "string" and w.name:match("^kt_.+_screen$") and type(w.close) == "function"
                and type(w.header) == "function" and type(w.bottomBar) == "function" then
                return function() w:close() end
            end
        end
        local orig_show = UIManager.show
        UIManager.show = function(self, w, ...)
            if type(w) ~= "table" or w.kt_rules or type(w.name) ~= "string"
                or not (w.name == "kt_game" or w.name:match("^kt_.+_screen$")) then
                return orig_show(self, w, ...)
            end
            local cur = rawget(_G, "KT_CURRENT") or app
            local text = cur and RULES[cur]
            local close = app and closer(w)
            if text or close then
                w.kt_rules = true
                local u = Screen:getWidth() / 1072
                -- tiles sized to the title band (card games have a slim one), as the kit's own header does
                local hh = tonumber(w.kt_header) or math.floor(100 * u)
                local s = math.floor(hh * 0.72)
                local bx, by = math.floor((hh - s) / 2), math.floor((hh - s) / 2)
                local op = w.paintTo
                w.paintTo = function(this, bb, x, y)
                    op(this, bb, x, y)
                    pcall(function()
                        if text then
                            K.rrect(bb, x + bx, y + by, s, s, K.WHITE, math.floor(s / 5))
                            K.drawText(bb, "?", math.floor(s * 0.7), x + bx, y + by, s, s, K.BLACK, true)
                        end
                        if close then
                            local cx = x + Screen:getWidth() - bx - s
                            K.rrect(bb, cx, y + by, s, s, K.WHITE, math.floor(s / 5))
                            K.drawText(bb, "✕", math.floor(s * 0.7), cx, y + by, s, s, K.BLACK, true)
                        end
                    end)
                end
                local oh = w.handleEvent
                w.handleEvent = function(this, ev)
                    if ev and ev.handler == "onGesture" then
                        local g = ev.args and ev.args[1]
                        if g and g.ges == "tap" and g.pos and g.pos.y < by + s + 15 * u then
                            if text and g.pos.x < bx + s + 15 * u then
                                K.viewer("How to play", text)
                                return true
                            elseif close and g.pos.x > Screen:getWidth() - bx - s - 15 * u then
                                close()
                                return true
                            end
                        end
                    end
                    return oh(this, ev)
                end
            end
            return orig_show(self, w, ...)
        end
    end)
    if not okr then logger.warn("kt_kit rules:", err) end
end

return WidgetContainer:extend{ name = "kt_kit", is_doc_only = false }
