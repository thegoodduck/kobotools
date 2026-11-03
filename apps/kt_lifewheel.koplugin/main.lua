-- Life Wheel: Rate eight areas of life from 1 to 10 and see your balance as a colourful wheel; track it monthly
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lifewheel = function(on_close)
    local K = require("ktkit")
    local st = K.settings("lifewheel")
    local AREAS = { "Health", "Career", "Money", "Family", "Friends", "Romance", "Growth", "Fun" }
    local cur = st:readSetting("cur") or { 6, 6, 6, 6, 6, 6, 6, 6 }
    local hist = st:readSetting("hist") or {}
    local G
    local function save() st:saveSetting("cur", cur); st:saveSetting("hist", hist); st:flush() end
    local function geom(w, h) local R = math.floor(math.min(w, h * 0.8) / 2) - 40; return w / 2, R + 30, R end
    local function paint(bb, x, y, w, h)
        local cx, cy, R = geom(w, h)
        cx, cy = x + cx, y + cy
        local n = #AREAS
        for i = 1, n do
            local a0, a1 = -math.pi / 2 + (i - 1) * 2 * math.pi / n, -math.pi / 2 + i * 2 * math.pi / n
            -- faint full wedge
            local pts = { cx, cy }
            for k = 0, 10 do local a = a0 + (a1 - a0) * k / 10; pts[#pts + 1] = cx + R * math.cos(a); pts[#pts + 1] = cy + R * math.sin(a) end
            K.poly(bb, pts, K.LSEQ[(i - 1) % #K.LSEQ + 1] or K.LIGHT)
            local r = R * cur[i] / 10
            pts = { cx, cy }
            for k = 0, 10 do local a = a0 + (a1 - a0) * k / 10; pts[#pts + 1] = cx + r * math.cos(a); pts[#pts + 1] = cy + r * math.sin(a) end
            K.poly(bb, pts, K.SEQ[(i - 1) % #K.SEQ + 1])
            local am = (a0 + a1) / 2
            K.drawText(bb, AREAS[i] .. " " .. cur[i], 22, cx + (R + 0) * 0.62 * math.cos(am) - 70, cy + R * 0.62 * math.sin(am) - 14, 140, 28, K.BLACK, true)
        end
        for k = 2, 10, 2 do K.circle(bb, cx, cy, R * k / 10, K.GRAY, 1) end
        local sum = 0
        for _, v in ipairs(cur) do sum = sum + v end
        local lo, li = 11, 1
        for i, v in ipairs(cur) do if v < lo then lo, li = v, i end end
        K.drawText(bb, string.format("Average %s / 10 · lowest: %s — a good place to focus", K.fmt(sum / n, 1), AREAS[li]), 24, x, cy + R + 20, w, 34, K.DARK, true)
        if #hist > 0 then K.drawText(bb, "Last saved " .. hist[#hist].d .. " (average " .. K.fmt(hist[#hist].avg, 1) .. ")", 20, x, cy + R + 56, w, 28, K.GRAY) end
    end
    local function tap(tx, ty)
        local cx, cy, R = geom(G.bw, G.bh)
        local dx, dy = tx - cx, ty - cy
        local r = math.sqrt(dx * dx + dy * dy)
        if r > R * 1.05 then return end
        local a = (math.atan2(dy, dx) + math.pi / 2) % (2 * math.pi)
        local i = math.floor(a / (2 * math.pi / #AREAS)) + 1
        cur[i] = K.clamp(math.ceil(r / R * 10), 1, 10)
        save(); G.redraw()
    end
    G = K.game{ title = "Life Wheel", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Save snapshot", callback = function() local s = 0 for _, v in ipairs(cur) do s = s + v end hist[#hist + 1] = { d = K.today(), v = K.copy(cur), avg = s / #cur }; save(); G.set("Saved — compare next month"); G.redraw() end },
          { text = "History", callback = function()
              local t = {}
              for k = #hist, 1, -1 do local e = hist[k]; local parts = {} for i, a in ipairs(AREAS) do parts[i] = a:sub(1, 3) .. " " .. e.v[i] end t[#t + 1] = e.d .. "  avg " .. K.fmt(e.avg, 1) .. "\n   " .. table.concat(parts, " · ") end
              K.viewer("Life wheel history", #t > 0 and table.concat(t, "\n\n") or "No snapshots yet.")
          end } } } }
    G.set("Tap inside a slice: nearer the edge = higher score"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lifewheel", is_doc_only = false }
