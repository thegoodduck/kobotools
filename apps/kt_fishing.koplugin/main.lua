-- Fishing: Cast your line at different depths and times of day; catch 20 kinds of colourful fish for your logbook
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fishing = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("fishing")
    local log = st:readSetting("log") or {}
    local depth, tod, msg, last, G = 2, 1, "Choose a depth and cast!", nil, nil
    local TOD = { "Morning", "Noon", "Evening", "Night" }
    local FISH = {
        { "Minnow", 1, { 1, 2, 3 }, 0.5, K.C.lblue, 5 }, { "Perch", 1, { 1, 3 }, 0.4, K.C.lime, 8 }, { "Sunfish", 1, { 2 }, 0.3, K.C.yellow, 10 }, { "Trout", 2, { 1, 3 }, 0.3, K.C.pink, 18 },
        { "Bass", 2, { 1, 2, 3 }, 0.3, K.C.green, 20 }, { "Pike", 2, { 3, 4 }, 0.2, K.C.teal, 30 }, { "Salmon", 2, { 1 }, 0.15, K.C.orange, 40 }, { "Catfish", 3, { 4 }, 0.3, K.C.brown, 25 },
        { "Carp", 3, { 2, 3 }, 0.3, K.C.lbrown, 15 }, { "Eel", 3, { 4 }, 0.2, K.DARK, 35 }, { "Sturgeon", 4, { 3, 4 }, 0.08, K.GRAY, 120 }, { "Goldfish", 1, { 2 }, 0.05, K.C.orange, 60 },
        { "Rainbow trout", 2, { 1 }, 0.08, K.C.purple, 70 }, { "Glowfin", 4, { 4 }, 0.06, K.C.cyan, 150 }, { "Old boot", 3, { 1, 2, 3, 4 }, 0.1, K.rgb(0x60, 0x40, 0x20), 0 },
        { "Muskie", 3, { 3 }, 0.07, K.C.navy, 90 }, { "Walleye", 3, { 3, 4 }, 0.15, K.C.yellow, 28 }, { "Crappie", 2, { 1, 4 }, 0.2, K.LIGHT, 12 }, { "Snapping turtle", 4, { 2 }, 0.05, K.C.green, 100 },
        { "Lake monster?!", 4, { 4 }, 0.01, K.C.red, 500 },
    }
    local function save() st:saveSetting("log", log); st:flush() end
    local function fishShape(bb, cx, cy, s, c)
        K.poly(bb, { cx - s * 0.9, cy, cx - s * 1.5, cy - s * 0.5, cx - s * 1.5, cy + s * 0.5 }, c)
        K.circle(bb, cx, cy, s * 0.6, c); K.circle(bb, cx + s * 0.4, cy, s * 0.5, c); K.circle(bb, cx - s * 0.4, cy, s * 0.45, c)
        K.circle(bb, cx + s * 0.6, cy - s * 0.12, s * 0.1, K.WHITE); K.circle(bb, cx + s * 0.62, cy - s * 0.12, s * 0.05, K.BLACK)
    end
    local function paint(bb, x, y, w, h)
        local skyc = ({ K.rgb(0xFF, 0xE0, 0xB0), K.rgb(0xB8, 0xE0, 0xFF), K.rgb(0xF0, 0x90, 0x70), K.rgb(0x20, 0x20, 0x50) })[tod]
        K.fill(bb, x, y, w, 160, skyc)
        K.fill(bb, x + 40, y + 120, 260, 40, K.rgb(0x80, 0x50, 0x30))
        K.line(bb, x + 260, y + 120, x + 420, y + 40, 4, K.rgb(0x40, 0x30, 0x20))
        local wh = h - 160 - 120
        for d = 1, 4 do K.fill(bb, x, y + 160 + (d - 1) * wh / 4, w, wh / 4 + 1, K.rgb(math.floor(80 - d * 15), math.floor(160 - d * 25), math.floor(220 - d * 30))) end
        local hy = y + 160 + (depth - 0.5) * wh / 4
        K.line(bb, x + 420, y + 40, x + 420, hy, 2, K.WHITE)
        K.circle(bb, x + 420, hy, 8, K.C.red)
        for d = 1, 4 do K.drawTextL(bb, ({ "Shallow", "Mid", "Deep", "Very deep" })[d], 20, x + 20, y + 160 + (d - 1) * wh / 4 + 8, K.WHITE, true) end
        if last then fishShape(bb, x + w - 220, hy, 60, last[5]) end
        local caught = 0
        for _ in pairs(log) do caught = caught + 1 end
        K.drawWrapped(bb, msg .. "   Logbook: " .. caught .. "/" .. #FISH .. " species.", 24, x + 20, y + h - 110, w - 40, K.BLACK, true)
    end
    local function cast()
        local pool, total = {}, 0
        for _, f in ipairs(FISH) do
            local okTime = false
            for _, t in ipairs(f[3]) do if t == tod then okTime = true end end
            if f[2] == depth and okTime then pool[#pool + 1] = f; total = total + f[4] end
        end
        if math.random() < 0.3 or total == 0 then last = nil; msg = "Nothing bites…" else
            local r = math.random() * total
            for _, f in ipairs(pool) do r = r - f[4]; if r <= 0 then last = f break end end
            last = last or pool[#pool]
            local size = math.floor((0.6 + math.random() * 0.8) * 100) / 100
            local isNew = not log[last[1]]
            log[last[1]] = math.max(log[last[1]] or 0, size)
            save()
            msg = (isNew and "NEW! " or "") .. "You caught a " .. last[1] .. (last[6] > 0 and (" (" .. K.fmt(size * 30, 0) .. " cm)") or "") .. "!"
        end
        tod = tod % 4 + (math.random() < 0.3 and 1 or 0); if tod > 4 then tod = 1 end
        G.set(TOD[tod] .. " · depth " .. depth); G.redraw()
    end
    G = K.game{ title = "Fishing", color = K.C.blue, paint = paint, on_close = on_close, tap = function() cast() end, rows = {
        { { text = "Shallower", callback = function() depth = math.max(1, depth - 1); G.set(TOD[tod] .. " · depth " .. depth); G.redraw() end },
          { text = "Deeper", callback = function() depth = math.min(4, depth + 1); G.set(TOD[tod] .. " · depth " .. depth); G.redraw() end },
          { text = "Cast!", callback = cast },
          { text = "Logbook", callback = function()
              local t = {}
              for _, f in ipairs(FISH) do t[#t + 1] = (log[f[1]] and ("✓ " .. f[1] .. "  (best " .. K.fmt(log[f[1]] * 30, 0) .. " cm)") or ("? " .. string.rep("·", #f[1]) .. "  — " .. ({ "shallow", "mid", "deep", "very deep" })[f[2]] .. ", " .. table.concat((function() local o = {} for i, tt in ipairs(f[3]) do o[i] = TOD[tt]:lower() end return o end)(), "/"))) end
              K.viewer("Logbook", table.concat(t, "\n"), { font_size = 24 })
          end } } } }
    G.set(TOD[tod] .. " · depth " .. depth); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fishing", is_doc_only = false }
