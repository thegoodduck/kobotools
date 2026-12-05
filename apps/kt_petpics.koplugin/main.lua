-- Dogs & Cats: Endless photos of dogs by breed and random cats, in full colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.petpics = function(on_close)
    local K = require("ktkit")
    local BREEDS = { { "Random dog", nil }, { "Labrador", "labrador" }, { "Golden retriever", "retriever/golden" }, { "Corgi", "pembroke" }, { "Husky", "husky" }, { "Beagle", "beagle" },
        { "Pug", "pug" }, { "Shiba Inu", "shiba" }, { "Poodle", "poodle/standard" }, { "Border collie", "collie/border" }, { "Dachshund", "dachshund" }, { "Samoyed", "samoyed" },
        { "German shepherd", "germanshepherd" }, { "Dalmatian", "dalmatian" }, { "Bernese mountain dog", "mountain/bernese" }, { "Chihuahua", "chihuahua" } }
    local sources = {}
    sources[1] = { "Random cat", get = function()
        local d = K.getJSON("https://cataas.com/cat/cute?json=true")
        if not d or not d.url then return nil, "the cat service did not answer — tap Refresh" end
        local u = d.url:find("^http") and d.url or ("https://cataas.com" .. d.url)
        return u, "A random cute cat from cataas.com" .. (d.tags and #d.tags > 0 and (" · " .. table.concat(d.tags, ", "):sub(1, 60)) or "")
    end }
    for _, b in ipairs(BREEDS) do
        sources[#sources + 1] = { b[1], get = function()
            local d = K.getJSON(b[2] and ("https://dog.ceo/api/breed/" .. b[2] .. "/images/random") or "https://dog.ceo/api/breeds/image/random")
            if not d or type(d.message) ~= "string" then return nil, "the dog service did not answer — tap Refresh" end
            local breed = d.message:match("/breeds/([^/]+)/") or ""
            return d.message, b[1] .. (b[2] and "" or (" · " .. breed:gsub("-", " "))) .. " · tap Refresh for another"
        end }
    end
    K.imageViewer{ title = "Dogs & Cats", color = K.C.brown, bg = K.WHITE, on_close = on_close, sources = sources }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_petpics", is_doc_only = false }
