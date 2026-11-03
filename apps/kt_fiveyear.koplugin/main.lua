-- Five-Year Journal: One line a day; see what you wrote on this date in previous years, in colour by year
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fiveyear = function(on_close)
    local K = require("ktkit")
    local st = K.settings("fiveyear")
    local notes = st:readSetting("notes") or {}
    local cur = K.dayNum(K.today())
    local G
    local function md(dn) return os.date("%m-%d", dn * 86400 + 43200) end
    local function yr(dn) return tonumber(os.date("%Y", dn * 86400 + 43200)) end
    local function paint(bb, x, y, w, h)
        K.drawText(bb, os.date("%A %d %B", cur * 86400 + 43200), 40, x, y + 6, w, 56, K.C.teal, true)
        local y0 = yr(cur)
        local bh = math.floor((h - 90) / 5)
        for i = 0, 4 do
            local year = y0 - i
            local key = string.format("%04d-%s", year, md(cur))
            local by = y + 76 + i * bh
            local c = K.SEQ[(year % 12) + 1]
            K.rbox(bb, x + 16, by + 6, w - 32, bh - 12, i == 0 and K.C.lyellow or K.WHITE, c, 4, 16)
            K.rrect(bb, x + 16, by + 6, 120, bh - 12, c, 16)
            K.drawText(bb, tostring(year), 30, x + 16, by + 6, 120, bh - 12, K.WHITE, true)
            local txt = notes[key]
            K.drawWrapped(bb, txt or (i == 0 and "Tap to write today's line…" or "—"), 26, x + 156, by + 20, w - 200, txt and K.BLACK or K.GRAY)
        end
    end
    local function tap(tx, ty)
        local bh = math.floor((G.bh - 90) / 5)
        local i = math.floor((ty - 76) / bh)
        if i < 0 or i > 4 then return end
        local key = string.format("%04d-%s", yr(cur) - i, md(cur))
        K.input("Line for " .. key, "One line about this day", function(t)
            notes[key] = t ~= "" and t or nil
            st:saveSetting("notes", notes); st:flush(); G.redraw()
        end, notes[key] or "")
    end
    local function count() local n = 0 for _ in pairs(notes) do n = n + 1 end return n end
    G = K.game{ title = "Five-Year Journal", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀ Day", callback = function() cur = cur - 1; G.redraw() end }, { text = "Today", callback = function() cur = K.dayNum(K.today()); G.redraw() end },
          { text = "Day ▶", callback = function() cur = cur + 1; G.redraw() end },
          { text = "All lines", callback = function()
              local keys = {}
              for k in pairs(notes) do keys[#keys + 1] = k end
              table.sort(keys, function(a, b) return a > b end)
              local t = {}
              for _, k in ipairs(keys) do t[#t + 1] = k .. "  " .. notes[k] end
              K.viewer("All lines (" .. #keys .. ")", #t > 0 and table.concat(t, "\n\n") or "Nothing written yet.")
          end } } } }
    G.set(count() .. " lines written · tap a year to write"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fiveyear", is_doc_only = false }
