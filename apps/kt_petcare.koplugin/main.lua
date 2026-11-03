-- Pet Care: Feeding, walks, medicine and vet visits for your pets, with today's checklist
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.petcare = function(on_close)
    local K = require("ktkit")
    local st = K.settings("petcare")
    local pets = st:readSetting("pets") or { { name = "Pet", kind = "dog", vet = "" } }
    local log = st:readSetting("log") or {}
    local TASKS = { "Breakfast", "Dinner", "Walk", "Water", "Medicine", "Play" }
    local m
    local build
    local function save() st:saveSetting("pets", pets); st:saveSetting("log", log); st:flush() end
    local function k(p, t) return K.today() .. "|" .. p .. "|" .. t end
    build = function()
        local items = {}
        for _, p in ipairs(pets) do
            items[#items + 1] = { text = "— " .. p.name .. " (" .. p.kind .. ")" .. (p.vet ~= "" and ("  · next vet " .. p.vet) or ""), callback = function()
                K.form(p.name, { { "Name", p.name }, { "Kind", p.kind }, { "Next vet visit YYYY-MM-DD", p.vet } }, function(v) p.name, p.kind, p.vet = v[1], v[2], v[3]; save(); build() end) end }
            for _, t in ipairs(TASKS) do
                local done = log[k(p.name, t)]
                items[#items + 1] = { text = "    " .. (done and "☑ " or "☐ ") .. t, mandatory = done or nil, callback = function() log[k(p.name, t)] = (not done) and os.date("%H:%M") or nil; save(); build() end }
            end
        end
        items[#items + 1] = { text = "＋ Add pet", callback = function() K.form("New pet", { { "Name", "" }, { "Kind", "cat" }, { "Next vet visit", "" } }, function(v) if v[1] ~= "" then pets[#pets + 1] = { name = v[1], kind = v[2], vet = v[3] }; save(); build() end end) end }
        local cut = K.dayNum(K.today()) - 30
        for key in pairs(log) do if (K.dayNum(key:sub(1, 10)) or 0) < cut then log[key] = nil end end
        if m then K.refill(m, "Pet Care · " .. K.today(), items) else m = K.menu{ title = "Pet Care · " .. K.today(), items = items, on_close = on_close, per_page = 12 } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_petcare", is_doc_only = false }
