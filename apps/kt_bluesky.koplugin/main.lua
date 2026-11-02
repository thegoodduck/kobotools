-- Bluesky Reader: Read public Bluesky profiles' posts (no login)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bluesky = function(on_close)
    local K = require("ktkit")
    local st = K.settings("bluesky")
    local handles = st:readSetting("handles") or { "bsky.app", "nasa.gov", "theguardian.com", "nytimes.com", "atproto.com" }
    local m
    local function show(h)
        K.work("Loading @" .. h .. "…", function()
            return K.getJSON("https://public.api.bsky.app/xrpc/app.bsky.feed.getAuthorFeed?limit=40&actor=" .. K.urlencode(h))
        end, function(data, err)
            if not data or not data.feed then K.info("Could not load: " .. tostring(err)) return end
            local list = {}
            for _, f in ipairs(data.feed) do
                local p = f.post or {}
                local rec = p.record or {}
                local who = p.author and (p.author.displayName or p.author.handle) or "?"
                local txt = rec.text or ""
                list[#list + 1] = { text = (f.reason and "↻ " or "") .. who .. ": " .. txt:gsub("\n", " "), callback = function()
                    K.viewer(who, txt .. string.format("\n\n♥ %d   ↻ %d   replies %d\n%s", p.likeCount or 0, p.repostCount or 0, p.replyCount or 0, (rec.createdAt or ""):sub(1, 16)), { font_size = 28 })
                end }
            end
            K.menu{ title = "@" .. h, items = list, multiline = true, max_lines = 4, per_page = 7 }
        end)
    end
    local function build()
        local items = {}
        for i, h in ipairs(handles) do items[#items + 1] = { text = "@" .. h, callback = function() show(h) end,
            hold_callback = function() table.remove(handles, i); st:saveSetting("handles", handles); st:flush(); build() end } end
        items[#items + 1] = { text = "＋ Follow a handle", callback = function() K.input("Handle", "e.g. someone.bsky.social", function(t)
            t = t:gsub("^@", ""):gsub("%s", ""); if t ~= "" then handles[#handles + 1] = t; st:saveSetting("handles", handles); st:flush(); build() end end) end }
        if m then K.refill(m, "Bluesky (hold = remove)", items) else m = K.menu{ title = "Bluesky (hold = remove)", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bluesky", is_doc_only = false }
