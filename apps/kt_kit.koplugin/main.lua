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

return WidgetContainer:extend{ name = "kt_kit", is_doc_only = false }
