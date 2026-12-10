-- kobotools: Claude Chat. Talks to the Claude API directly (no PC), with the person's own API key.
-- The app itself is in app.lua, read the first time it is opened, so KOReader doesn't parse
-- every app at each start (see tools/stubify-apps.py). This stub also adds "Ask Claude" to the
-- reader's highlight menu, but only once an API key has been saved in the app.
local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
if dir:sub(1, 1) ~= "/" then dir = require("libs/libkoreader-lfs").currentdir() .. "/" .. dir end
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.claude = function(...) return dofile(dir .. "/app.lua")(...) end

local Plugin = require("ui/widget/container/widgetcontainer"):extend{ name = "kt_claude", is_doc_only = false }

-- same place kt_common's KT.dataDir("claude") uses, without creating folders just to look
local function hasKey()
    local lfs = require("libs/libkoreader-lfs")
    local base = lfs.attributes("/mnt/onboard", "mode") == "directory" and "/mnt/onboard/.kobotools"
        or (require("datastorage"):getDataDir() .. "/kobotools")
    local path = base .. "/claude/settings.lua"
    if lfs.attributes(path, "mode") ~= "file" then return false end
    local key = require("luasettings"):open(path):readSetting("api_key")
    return type(key) == "string" and key ~= ""
end

function Plugin:init()
    if not (self.document and self.ui and self.ui.highlight and self.ui.highlight.addToHighlightDialog) then return end
    if not hasKey() then return end
    -- "12_" sorts it next to the other plugin entries, before "12_search" (kept last)
    self.ui.highlight:addToHighlightDialog("12_ask_claude", function(this)
        return {
            text = "Ask Claude",
            callback = function()
                local text = this.selected_text and this.selected_text.text
                if not text or text == "" then return end
                text = require("util").cleanupSelectedText(text)
                local title
                pcall(function() title = this.ui.doc_props and (this.ui.doc_props.display_title or this.ui.doc_props.title) end)
                this:onClose()
                -- on_close does nothing here: the reader stays open underneath
                _G.KT_APPS.claude(function() end, { passage = text, book = title })
            end,
        }
    end)
end

return Plugin
