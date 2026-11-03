-- Lemmy: Read the Fediverse link aggregator: hot, top and new posts from lemmy.world communities
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lemmy = function(on_close)
    local K = require("ktkit")
    local st = K.settings("lemmy")
    local instance = st:readSetting("inst", "lemmy.world")
    local sort = st:readSetting("sort", "Hot")
    local m
    local load
    local function readPost(p)
        local post, c = p.post, p.counts or {}
        K.work("Loading comments…", function() return K.getJSON("https://" .. instance .. "/api/v3/comment/list?sort=Top&max_depth=1&limit=20&post_id=" .. post.id) end, function(d)
            local t = { post.name, "", "c/" .. (p.community and p.community.name or "?") .. " · ▲" .. tostring(c.score or 0) .. " · " .. tostring(c.comments or 0) .. " comments" }
            if post.url then t[#t + 1] = post.url end
            if post.body and post.body ~= "" then t[#t + 1] = "\n" .. post.body end
            t[#t + 1] = "\n——— top comments ———"
            for _, cm in ipairs(d and d.comments or {}) do
                t[#t + 1] = "\n" .. (cm.creator and cm.creator.name or "?") .. " (▲" .. tostring(cm.counts and cm.counts.score or 0) .. "):\n" .. (cm.comment and cm.comment.content or "")
            end
            local text = table.concat(t, "\n")
            if post.url then
                K.choose(post.name:sub(1, 60), { "Read post & comments", "Open link in Lite Web" }, function(i) if i == 1 then K.viewer("Post", text, { font_size = 24 }) else K.web(post.url) end end)
            else K.viewer("Post", text, { font_size = 24 }) end
        end)
    end
    load = function()
        K.work("Loading " .. instance .. "…", function() return K.getJSON("https://" .. instance .. "/api/v3/post/list?type_=All&limit=40&sort=" .. sort) end, function(d)
            local items = {
                { text = "Sort: " .. sort, callback = function() local o = { "Hot", "Active", "New", "TopDay", "TopWeek" } K.choose("Sort", o, function(i) sort = o[i]; st:saveSetting("sort", sort); st:flush(); load() end) end },
                { text = "Instance: " .. instance, callback = function() K.input("Lemmy instance", "e.g. lemmy.world, lemmy.ml, programming.dev", function(t) if t ~= "" then instance = t:gsub("^https?://", ""):gsub("/.*", ""); st:saveSetting("inst", instance); st:flush(); load() end end, instance) end },
            }
            for _, p in ipairs(d and d.posts or {}) do
                items[#items + 1] = { text = p.post.name, mandatory = "▲" .. tostring(p.counts and p.counts.score or 0), callback = function() readPost(p) end }
            end
            if #items == 2 then items[#items + 1] = { text = "Could not load posts from " .. instance } end
            K.refill(m, "Lemmy · " .. instance, items)
        end)
    end
    m = K.menu{ title = "Lemmy", items = { { text = "Loading…" } }, on_close = on_close }
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lemmy", is_doc_only = false }
