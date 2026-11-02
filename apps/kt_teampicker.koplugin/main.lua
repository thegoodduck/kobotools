-- Team Picker: Random name picker and fair team splitter for games and classes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.teampicker = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("teampicker")
    local names = st:readSetting("names") or { "Alex", "Sam", "Jordan", "Taylor", "Casey", "Riley", "Morgan", "Jamie" }
    local G
    local result = {}
    local function save() st:saveSetting("names", names); st:flush() end
    local function paint(bb, x, y, w, h)
        if result.pick then
            K.rbox(bb, x, y + 40, w, 300, K.C.lyellow, K.C.orange, 5, 30)
            K.drawText(bb, result.pick, 110, x, y + 40, w, 300, K.C.red, true)
            return
        end
        if result.teams then
            local n = #result.teams
            local cw = math.floor(w / n)
            for t, team in ipairs(result.teams) do
                K.rbox(bb, x + (t - 1) * cw + 6, y, cw - 12, h - 10, K.LSEQ[t], K.SEQ[t], 4, 20)
                K.drawText(bb, "Team " .. t, 34, x + (t - 1) * cw, y + 10, cw, 50, K.SEQ[t], true)
                for i, nm in ipairs(team) do K.drawText(bb, nm, 30, x + (t - 1) * cw, y + 60 + i * 46, cw, 44, K.BLACK) end
            end
            return
        end
        K.drawText(bb, #names .. " names", 40, x, y, w, 60, K.BLACK, true)
        local per = math.max(1, math.ceil(#names / 2))
        for i, nm in ipairs(names) do
            local col = i <= per and 0 or 1
            K.drawText(bb, nm, 32, x + col * math.floor(w / 2), y + 80 + ((i - 1) % per) * 46, math.floor(w / 2), 44, K.SEQ[(i - 1) % #K.SEQ + 1])
        end
    end
    local function teams(n)
        local t = K.shuffle(K.copy(names))
        result = { teams = {} }
        for i = 1, n do result.teams[i] = {} end
        for i, nm in ipairs(t) do table.insert(result.teams[(i - 1) % n + 1], nm) end
        G.redraw(true)
    end
    G = K.game{ title = "Team Picker", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Pick one", bg = K.C.lyellow, callback = function() if #names > 0 then result = { pick = names[math.random(#names)] }; G.redraw(true) end end },
          { text = "2 teams", callback = function() teams(2) end }, { text = "3 teams", callback = function() teams(3) end }, { text = "4 teams", callback = function() teams(4) end } },
        { { text = "Edit names", callback = function() K.input("Names, one per line", "", function(t)
            names = {} for nm in t:gmatch("[^\n,]+") do nm = nm:gsub("^%s+", ""):gsub("%s+$", ""); if nm ~= "" then names[#names + 1] = nm end end
            save(); result = {}; G.redraw(true) end, table.concat(names, "\n"), false, true) end },
          { text = "Show list", callback = function() result = {}; G.redraw(true) end } } } }
    G.set("Tap Pick one or split into teams"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_teampicker", is_doc_only = false }
