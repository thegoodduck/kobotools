-- Spin the Wheel: A colourful decision wheel: add names or choices, spin, and it picks one at random
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.spinwheel = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("spinwheel")
    local items = st:readSetting("items") or { "Pizza", "Sushi", "Tacos", "Curry", "Salad", "Burgers" }
    local angle, picked = 0, nil
    local G
    local function save() st:saveSetting("items", items); st:flush() end
    local function paint(bb, x, y, w, h)
        local cx, cy = x + w / 2, y + h * 0.46
        local R = math.min(w, h * 0.85) / 2 - 30
        local n = #items
        for i = 1, n do
            local a0 = angle + (i - 1) * 2 * math.pi / n
            local a1 = a0 + 2 * math.pi / n
            local pts = { cx, cy }
            for k = 0, 16 do local a = a0 + (a1 - a0) * k / 16; pts[#pts + 1] = cx + R * math.cos(a); pts[#pts + 1] = cy + R * math.sin(a) end
            local col = K.SEQ[(i - 1) % #K.SEQ + 1]
            K.poly(bb, pts, col)
            local am = (a0 + a1) / 2
            local lbl = items[i]:sub(1, 12)
            K.drawText(bb, lbl, n > 10 and 18 or 24, cx + R * 0.62 * math.cos(am) - 80, cy + R * 0.62 * math.sin(am) - 16, 160, 32, K.lum(col) > 160 and K.BLACK or K.WHITE, true)
        end
        K.ring(bb, cx, cy, R, K.DARK, 5)
        K.circle(bb, cx, cy, 34, K.WHITE); K.ring(bb, cx, cy, 34, K.DARK, 4)
        -- pointer at the top
        K.poly(bb, { cx - 26, cy - R - 30, cx + 26, cy - R - 30, cx, cy - R + 20 }, K.BLACK)
        if picked then
            K.rrect(bb, x + 60, y + h - 110, w - 120, 80, K.C.yellow, 20)
            K.drawText(bb, "★ " .. picked .. " ★", 40, x + 60, y + h - 110, w - 120, 80, K.BLACK, true)
        end
    end
    local function spin()
        if #items < 2 then K.info("Add at least two choices.") return end
        angle = angle + math.random() * 2 * math.pi + 4 * math.pi
        local n = #items
        -- which slice is under the pointer (angle -pi/2)?
        local rel = ((-math.pi / 2 - angle) % (2 * math.pi))
        picked = items[math.floor(rel / (2 * math.pi / n)) + 1]
        G.redraw(true)
    end
    G = K.game{ title = "Spin the Wheel", color = K.C.orange, paint = paint, on_close = on_close, tap = function() spin() end, rows = {
        { { text = "SPIN!", callback = spin },
          { text = "Choices…", callback = function() K.input("Choices, one per line", "", function(t) local n = {} for l in t:gmatch("[^\n,]+") do l = l:gsub("^%s+", ""):gsub("%s+$", ""); if l ~= "" then n[#n + 1] = l end end if #n >= 2 then items = n; picked = nil; save(); G.redraw(true) end end, table.concat(items, "\n"), false, true) end },
          { text = "Remove pick", callback = function() if picked then for i, v in ipairs(items) do if v == picked then table.remove(items, i) break end end picked = nil; save(); G.redraw(true) end end },
          { text = "Presets…", callback = function() local P = { { "Yes / No", { "Yes", "No" } }, { "Dice 1–6", { "1", "2", "3", "4", "5", "6" } }, { "Chores", { "Dishes", "Laundry", "Vacuum", "Bins", "Bathroom", "Free pass!" } }, { "Weekend", { "Hike", "Movie", "Museum", "Board games", "Cook something new", "Read" } } }
              local o = {} for i, p in ipairs(P) do o[i] = p[1] end K.choose("Preset", o, function(i) items = K.copy(P[i][2]); picked = nil; save(); G.redraw(true) end) end } } } }
    G.set("Tap the wheel or SPIN"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_spinwheel", is_doc_only = false }
