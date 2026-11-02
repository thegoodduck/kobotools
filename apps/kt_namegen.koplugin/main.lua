-- Name Generator: Fantasy, sci-fi, place, tavern and band names for stories and games
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.namegen = function(on_close)
    local K = require("ktkit")
    K.seed()
    local function r(t) return t[math.random(#t)] end
    local GEN = {
        ["Elvish"] = function() return r({ "Ae", "Ela", "Gal", "Leg", "Thra", "Cel", "Fin", "Ili", "Lua", "Syl", "Ara", "Nim" }) .. r({ "dor", "las", "riel", "wen", "thir", "anor", "ion", "ael", "ith", "orin" }) end,
        ["Dwarvish"] = function() return r({ "Thor", "Bal", "Dur", "Gim", "Brom", "Kaz", "Grun", "Dwal", "Hrot", "Mor" }) .. r({ "in", "ak", "grim", "li", "dun", "rek", "bur", "nar", "ok" }) .. " " .. r({ "Ironfist", "Stonebeard", "Deepdelver", "Oakshield", "Goldvein", "Hammerhand" }) end,
        ["Sci-fi"] = function() return r({ "Zor", "Kai", "Vex", "Nyx", "Rho", "Tal", "Xen", "Ory", "Juno", "Cass" }) .. r({ "-7", "ian", "ara", "on", "us", "ix", " Prime", "ova", "eth" }) .. " " .. r({ "Okonkwo", "Vance", "Sato", "Reyes", "Laurent", "Kade", "Moreau", "Ishikawa" }) end,
        ["Town"] = function() return r({ "Ash", "Raven", "Mill", "Stone", "Briar", "Wolf", "Elder", "Kings", "Salt", "Thorn", "Oak", "Frost" }) .. r({ "ford", "wick", "bury", "haven", "mere", "holt", "stead", "cliff", "dale", "port", "watch" }) end,
        ["Tavern"] = function() return "The " .. r({ "Prancing", "Drunken", "Golden", "Sleeping", "Rusty", "Laughing", "Crooked", "Silver", "Wandering", "Howling" }) .. " " .. r({ "Pony", "Dragon", "Goose", "Kettle", "Anchor", "Fox", "Lantern", "Barrel", "Crow", "Stag" }) end,
        ["Band"] = function() return r({ "The ", "", "" }) .. r({ "Velvet", "Neon", "Paper", "Electric", "Midnight", "Glass", "Cosmic", "Wild", "Hollow", "静" == "" and "" or "Silent" }) .. " " .. r({ "Owls", "Tigers", "Machines", "Rivers", "Ghosts", "Satellites", "Pilots", "Gardens", "Hearts", "Kings" }) end,
        ["Spaceship"] = function() return r({ "ISS ", "HMS ", "SSV ", "" }) .. r({ "Endurance", "Dawn Treader", "Wayfarer", "Persistence", "Starling", "Leviathan", "Quiet Thunder", "Second Chance", "Halcyon", "Covenant" }) end,
        ["Villain"] = function() return r({ "Lord", "Countess", "Doctor", "Baron", "The", "Madame", "General" }) .. " " .. r({ "Malvora", "Grimsby", "Nocturne", "Vexillum", "Ashgrave", "Blackthorn", "Sorrowind", "Kruul" }) end,
        ["Pet"] = function() return r({ "Biscuit", "Pickles", "Mochi", "Captain", "Waffles", "Noodle", "Pepper", "Ziggy", "Clementine", "Bean", "Pumpkin", "Sir Fluff" }) end,
    }
    local kinds = {} for k in pairs(GEN) do kinds[#kinds + 1] = k end
    table.sort(kinds)
    local st = K.settings("namegen")
    local favs = st:readSetting("favs") or {}
    local m
    local build
    build = function(kind)
        local items = {}
        if kind then
            for _ = 1, 12 do
                local n = GEN[kind]()
                items[#items + 1] = { text = n, callback = function() favs[#favs + 1] = kind .. ": " .. n; st:saveSetting("favs", favs); st:flush(); K.info("★ Saved " .. n, 1) end }
            end
            items[#items + 1] = { text = "↻ More " .. kind .. " names", callback = function() build(kind) end }
            items[#items + 1] = { text = "⬅ All kinds", callback = function() build(nil) end }
        else
            for _, k in ipairs(kinds) do items[#items + 1] = { text = k, callback = function() build(k) end } end
            items[#items + 1] = { text = "★ Favourites (" .. #favs .. ")", callback = function() K.viewer("Favourite names", #favs > 0 and table.concat(favs, "\n") or "Tap a generated name to save it") end }
        end
        local title = kind and (kind .. " names (tap = save)") or "Name Generator"
        if m then K.refill(m, title, items) else m = K.menu{ title = title, items = items, on_close = on_close, per_page = 14 } end
    end
    build(nil)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_namegen", is_doc_only = false }
