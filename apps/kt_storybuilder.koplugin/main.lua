-- Story Builder: Write branching choose-your-own-adventure stories, then play them
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.storybuilder = function(on_close)
    local K = require("ktkit")
    local st = K.settings("storybuilder")
    local stories = st:readSetting("stories") or {
        { title = "The Lighthouse", nodes = {
            start = { text = "You wake in a lighthouse at midnight. The lamp is dark.", choices = { { "Climb the stairs", "stairs" }, { "Open the door", "door" } } },
            stairs = { text = "At the top you relight the lamp. A ship turns safely away. The end.", choices = {} },
            door = { text = "A storm howls outside. You slam the door and climb instead.", choices = { { "Climb", "stairs" } } },
        } } }
    local m
    local top
    local function save() st:saveSetting("stories", stories); st:flush() end
    local function play(s, id)
        local n = s.nodes[id]
        if not n then K.info("Missing page: " .. tostring(id)) return end
        local opts = {}
        for _, c in ipairs(n.choices or {}) do opts[#opts + 1] = c[1] end
        if #opts == 0 then K.viewer(s.title, n.text .. "\n\n— THE END —", { font_size = 32 }) return end
        local v
        v = K.viewer(s.title, n.text, { font_size = 32, buttons = { (function()
            local row = {}
            for i, c in ipairs(n.choices) do row[#row + 1] = { text = c[1], callback = function() K.close(v); play(s, c[2]) end } end
            return row
        end)() } })
    end
    local function editNode(s, id)
        local n = s.nodes[id] or { text = "", choices = {} }
        s.nodes[id] = n
        local items = {
            { text = "✎ Text: " .. (n.text ~= "" and n.text:sub(1, 60) or "(empty)"), callback = function() K.input("Page " .. id, "", function(t) n.text = t; save(); editNode(s, id) end, n.text, false, true) end },
        }
        for i, c in ipairs(n.choices) do
            items[#items + 1] = { text = "→ " .. c[1] .. "  ⇒ " .. c[2], callback = function()
                K.choose(c[1], { "Edit page " .. c[2], "Delete choice" }, function(a) if a == 1 then editNode(s, c[2]) else table.remove(n.choices, i); save(); editNode(s, id) end end)
            end }
        end
        items[#items + 1] = { text = "＋ Add choice", callback = function() K.form("New choice", { { "Choice text", "" }, { "Goes to page (name)", "page" .. (#n.choices + 2) } }, function(v)
            if v[1] ~= "" and v[2] ~= "" then n.choices[#n.choices + 1] = { v[1], v[2] }; s.nodes[v[2]] = s.nodes[v[2]] or { text = "", choices = {} }; save(); editNode(s, id) end end) end }
        items[#items + 1] = { text = "All pages", callback = function()
            local its = {}
            for pid, pn in pairs(s.nodes) do its[#its + 1] = { text = pid .. ": " .. pn.text:sub(1, 40), callback = function() editNode(s, pid) end } end
            K.menu{ title = s.title .. " pages", items = its }
        end }
        items[#items + 1] = { text = "▶ Play from start", callback = function() play(s, "start") end }
        items[#items + 1] = { text = "⬆ All stories", callback = top }
        K.refill(m, s.title .. " › " .. id, items)
    end
    top = function()
        local items = {}
        for i, s in ipairs(stories) do
            items[#items + 1] = { text = s.title, mandatory = (function() local n = 0 for _ in pairs(s.nodes) do n = n + 1 end return n .. " pages" end)(), callback = function()
                K.choose(s.title, { "Play", "Edit", "Delete" }, function(a)
                    if a == 1 then play(s, "start") elseif a == 2 then editNode(s, "start") else K.confirm("Delete story?", function() table.remove(stories, i); save(); top() end) end
                end) end }
        end
        items[#items + 1] = { text = "＋ New story", callback = function() K.input("Story title", "", function(t) if t ~= "" then stories[#stories + 1] = { title = t, nodes = { start = { text = "", choices = {} } } }; save(); editNode(stories[#stories], "start") end end) end }
        if m then K.refill(m, "Story Builder", items) else m = K.menu{ title = "Story Builder", items = items, on_close = on_close } end
    end
    top()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_storybuilder", is_doc_only = false }
