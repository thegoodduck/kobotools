-- Mind Map: Radial colour mind maps: a central topic with branches and sub-ideas
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mindmap = function(on_close)
    local K = require("ktkit")
    local st = K.settings("mindmap")
    local map = st:readSetting("map") or { t = "My project", kids = { { t = "Ideas", kids = { { t = "Brainstorm" } } }, { t = "Tasks", kids = {} }, { t = "People", kids = {} } } }
    local G
    local hits = {}
    local function save() st:saveSetting("map", map); st:flush() end
    local function paint(bb, x, y, w, h)
        hits = {}
        local cx, cy = x + w / 2, y + h / 2
        local n = #map.kids
        local R1, R2 = math.min(w, h) * 0.28, math.min(w, h) * 0.44
        for i, k in ipairs(map.kids) do
            local a = (i - 1) / math.max(1, n) * 2 * math.pi - math.pi / 2
            local bx, by = cx + math.cos(a) * R1, cy + math.sin(a) * R1
            local col = K.SEQ[(i - 1) % #K.SEQ + 1]
            K.line(bb, cx, cy, bx, by, 8, col)
            local m = #(k.kids or {})
            for j, s in ipairs(k.kids or {}) do
                local spread = math.min(1.2, 0.35 * m)
                local aa = a + (m > 1 and ((j - 1) / (m - 1) - 0.5) * spread or 0)
                local sx, sy = cx + math.cos(aa) * R2, cy + math.sin(aa) * R2
                K.line(bb, bx, by, sx, sy, 3, col)
                local tw = K.textWidth(s.t, 22) + 20
                K.rbox(bb, sx - tw / 2, sy - 20, tw, 40, K.LSEQ[(i - 1) % #K.LSEQ + 1], col, 2, 14)
                K.drawText(bb, s.t, 22, sx - tw / 2, sy - 20, tw, 40, K.BLACK)
                hits[#hits + 1] = { sx - tw / 2 - x, sy - 20 - y, tw, 40, k, j }
            end
            local tw = K.textWidth(k.t, 28, true) + 30
            K.rbox(bb, bx - tw / 2, by - 28, tw, 56, col, K.BLACK, 2, 20)
            K.drawText(bb, k.t, 28, bx - tw / 2, by - 28, tw, 56, K.WHITE, true)
            hits[#hits + 1] = { bx - tw / 2 - x, by - 28 - y, tw, 56, k }
        end
        local tw = K.textWidth(map.t, 36, true) + 50
        K.rbox(bb, cx - tw / 2, cy - 40, tw, 80, K.WHITE, K.BLACK, 5, 30)
        K.drawText(bb, map.t, 36, cx - tw / 2, cy - 40, tw, 80, K.BLACK, true)
        hits[#hits + 1] = { cx - tw / 2 - x, cy - 40 - y, tw, 80, map, nil, true }
    end
    local function tap(tx, ty)
        for i = #hits, 1, -1 do
            local hh = hits[i]
            if tx >= hh[1] and tx < hh[1] + hh[3] and ty >= hh[2] and ty < hh[2] + hh[4] then
                if hh[7] then
                    K.choose(map.t, { "Rename centre", "Add branch" }, function(a)
                        if a == 1 then K.input("Central topic", "", function(t) map.t = t; save(); G.redraw() end, map.t)
                        else K.input("New branch", "", function(t) if t ~= "" then table.insert(map.kids, { t = t, kids = {} }); save(); G.redraw(true) end end) end
                    end)
                elseif hh[6] then
                    local k, j = hh[5], hh[6]
                    K.choose(k.kids[j].t, { "Rename", "Delete" }, function(a)
                        if a == 1 then K.input("Rename", "", function(t) k.kids[j].t = t; save(); G.redraw() end, k.kids[j].t) else table.remove(k.kids, j); save(); G.redraw(true) end
                    end)
                else
                    local k = hh[5]
                    K.choose(k.t, { "Add idea", "Rename", "Delete branch" }, function(a)
                        if a == 1 then K.input("Idea under " .. k.t, "", function(t) if t ~= "" then k.kids = k.kids or {}; table.insert(k.kids, { t = t }); save(); G.redraw(true) end end)
                        elseif a == 2 then K.input("Rename", "", function(t) k.t = t; save(); G.redraw() end, k.t)
                        else for idx, b in ipairs(map.kids) do if b == k then table.remove(map.kids, idx) end end save(); G.redraw(true) end
                    end)
                end
                return
            end
        end
    end
    G = K.game{ title = "Mind Map", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Branch", callback = function() K.input("New branch", "", function(t) if t ~= "" then table.insert(map.kids, { t = t, kids = {} }); save(); G.redraw(true) end end) end },
          { text = "As outline", callback = function() local t = { map.t } for _, k in ipairs(map.kids) do t[#t + 1] = "  • " .. k.t; for _, s in ipairs(k.kids or {}) do t[#t + 1] = "      – " .. s.t end end K.viewer("Outline", table.concat(t, "\n")) end },
          { text = "New map", callback = function() K.confirm("Start a new mind map?", function() map = { t = "New topic", kids = {} }; save(); G.redraw(true) end) end } } } }
    G.set("Tap the centre or a branch to add ideas"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mindmap", is_doc_only = false }
