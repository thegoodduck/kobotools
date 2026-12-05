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
            local py = y + math.floor((h - 360) / 2)
            K.rbox(bb, x + 20, py, w - 40, 360, K.C.lyellow, K.C.orange, 5, 30)
            K.drawText(bb, result.pick, 110, x + 20, py, w - 40, 300, K.C.red, true)
            K.drawText(bb, "picked from " .. #names .. " names", 30, x + 20, py + 260, w - 40, 80, K.DARK)
            return
        end
        if result.teams then
            local n = #result.teams
            local cw = math.floor(w / n)
            for t, team in ipairs(result.teams) do
                K.rbox(bb, x + (t - 1) * cw + 6, y, cw - 12, h - 10, K.LSEQ[t], K.SEQ[t], 4, 20)
                K.drawText(bb, "Team " .. t, n > 3 and 34 or 44, x + (t - 1) * cw, y + 14, cw, 64, K.BLACK, true)
                -- rows grow to fill the column (big, readable names), capped so short teams don't look odd
                local rh = math.floor(math.min(110, (h - 110) / math.max(1, #team)))
                local fs = math.floor(math.min(n > 3 and 34 or 46, rh * 0.55, cw / 6))
                for i, nm in ipairs(team) do K.drawText(bb, nm, fs, x + (t - 1) * cw + 10, y + 90 + (i - 1) * rh, cw - 20, rh, K.BLACK) end
            end
            return
        end
        K.drawText(bb, #names .. " names", 44, x, y + 10, w, 70, K.BLACK, true)
        local cols = #names > 24 and 3 or (#names > 6 and 2 or 1)
        local per = math.max(1, math.ceil(#names / cols))
        local cw = math.floor(w / cols)
        local rh = math.floor(math.min(110, (h - 110) / per))
        local fs = math.floor(math.min(52, rh * 0.55))
        for i, nm in ipairs(names) do
            local col = math.floor((i - 1) / per)
            local r = (i - 1) % per
            K.rbox(bb, x + col * cw + 10, y + 100 + r * rh + 4, cw - 20, rh - 8, K.LSEQ[(i - 1) % #K.LSEQ + 1], K.SEQ[(i - 1) % #K.SEQ + 1], 2, 14)
            K.drawText(bb, nm, fs, x + col * cw + 10, y + 100 + r * rh + 4, cw - 20, rh - 8, K.BLACK)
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
