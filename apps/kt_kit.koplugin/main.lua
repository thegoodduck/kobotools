-- Shared UI kit for kobotools apps (module ktkit.lua). Not an app itself.
-- When KOReader runs as a Claude App (KT_APP set), it also colour-themes title bars
-- (menus, text viewers, dialogs) with the app category's colour.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local ok, K = pcall(require, "ktkit")
if ok then package.loaded["ktkit"] = K else logger.warn("kt_kit: ktkit failed:", K) end

local app = os.getenv("KT_APP")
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
        local orig = TitleBar.paintTo
        TitleBar.paintTo = function(self, bb, x, y)
            local sz = self:getSize()
            pcall(function()
                K.fill(bb, x, y, sz.w, sz.h, tint)
                K.fill(bb, x, y + sz.h - 6, sz.w, 6, accent)
            end)
            return orig(self, bb, x, y)
        end
        -- plain text buttons get the category tint (icon buttons and explicitly coloured ones are left alone)
        local Button = require("ui/widget/button")
        local orig_init = Button.init
        Button.init = function(self)
            if type(self.background) == "nil" and self.text and not self.icon and not self.kt_no_tint then
                self.background = tint
            end
            return orig_init(self)
        end
    end)
    if not okt then logger.warn("kt_kit theme:", err) end
end

-- How to play: games without a rules screen of their own get a "?" in the top-left corner of their
-- title band (texts in ktrules.lua, keyed by app name). The registry is wrapped so we know which app
-- is running, even when one app opens another (Find an App) in the same session.
if ok then
    local okr, err = pcall(function()
        local RULES = require("ktrules")
        local reg = rawget(_G, "KT_APPS") or {}
        _G.KT_APPS = reg
        local function wrap(name, fn) return function(...) _G.KT_CURRENT = name; return fn(...) end end
        for k, f in pairs(reg) do if type(f) == "function" then reg[k] = wrap(k, f) end end
        setmetatable(reg, { __newindex = function(t, k, v)
            if type(v) == "function" then v = wrap(k, v) end
            rawset(t, k, v)
        end })
        local UIManager = require("ui/uimanager")
        local Screen = require("device").screen
        local orig_show = UIManager.show
        UIManager.show = function(self, w, ...)
            local cur = rawget(_G, "KT_CURRENT") or app
            local text = cur and RULES[cur]
            if text and type(w) == "table" and not w.kt_rules and type(w.name) == "string"
                and (w.name == "kt_game" or w.name:match("^kt_.+_screen$")) then
                w.kt_rules = true
                local u = Screen:getWidth() / 1072
                local s, bx, by = math.floor(70 * u), math.floor(15 * u), math.floor(15 * u)
                local op = w.paintTo
                w.paintTo = function(this, bb, x, y)
                    op(this, bb, x, y)
                    pcall(function()
                        K.rrect(bb, x + bx, y + by, s, s, K.WHITE, math.floor(s / 5))
                        K.drawText(bb, "?", math.floor(50 * u), x + bx, y + by, s, s, K.BLACK, true)
                    end)
                end
                local oh = w.handleEvent
                w.handleEvent = function(this, ev)
                    if ev and ev.handler == "onGesture" then
                        local g = ev.args and ev.args[1]
                        if g and g.ges == "tap" and g.pos and g.pos.x < bx + s + 15 * u and g.pos.y < by + s + 15 * u then
                            K.viewer("How to play", text)
                            return true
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
