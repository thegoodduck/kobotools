-- Daily Standup: Yesterday, today, blockers: a quick daily log you can review week by week
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.standup = function(on_close)
    local K = require("ktkit")
    local st = K.settings("standup")
    local log = st:readSetting("log") or {}
    local day = K.today()
    local G
    local function save() st:saveSetting("log", log); st:flush() end
    local SECT = { { "y", "Yesterday I…", K.C.blue }, { "t", "Today I will…", K.C.green }, { "b", "Blockers", K.C.red } }
    local function paint(bb, x, y, w, h)
        local e = log[day] or {}
        K.drawText(bb, os.date("%A %d %B", K.dayNum(day) * 86400 + 43200), 32, x, y + 6, w, 44, K.C.navy, true)
        local sh = math.floor((h - 80) / 3)
        for i, s in ipairs(SECT) do
            local sy = y + 60 + (i - 1) * sh
            K.rbox(bb, x + 14, sy + 6, w - 28, sh - 12, K.WHITE, s[3], 4, 16)
            K.rrect(bb, x + 14, sy + 6, w - 28, 50, s[3], 16)
            K.drawTextL(bb, s[2], 26, x + 34, sy + 14, K.WHITE, true)
            K.drawWrapped(bb, e[s[1]] or "Tap to write…", 24, x + 34, sy + 70, w - 68, e[s[1]] and K.BLACK or K.GRAY)
        end
    end
    local function tap(tx, ty)
        local sh = math.floor((G.bh - 80) / 3)
        local i = math.floor((ty - 60) / sh) + 1
        local s = SECT[i]
        if not s then return end
        log[day] = log[day] or {}
        K.input(s[2], "", function(t) log[day][s[1]] = t ~= "" and t or nil; save(); G.redraw() end, log[day][s[1]] or "", false, true)
    end
    G = K.game{ title = "Daily Standup", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀ Day", callback = function() day = K.ymd(K.dayNum(day) - 1); G.redraw() end }, { text = "Today", callback = function() day = K.today(); G.redraw() end }, { text = "Day ▶", callback = function() day = K.ymd(K.dayNum(day) + 1); G.redraw() end },
          { text = "This week", callback = function()
              local t = {}
              local today = K.dayNum(K.today())
              for k = 6, 0, -1 do
                  local d = K.ymd(today - k)
                  local e = log[d]
                  if e then t[#t + 1] = os.date("%a %d %b", (today - k) * 86400 + 43200) .. "\n  Did: " .. (e.y or "—") .. "\n  Plan: " .. (e.t or "—") .. (e.b and ("\n  Blocked: " .. e.b) or "") end
              end
              K.viewer("This week", #t > 0 and table.concat(t, "\n\n") or "Nothing logged this week.")
          end } } } }
    G.set("Tap a section to write"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_standup", is_doc_only = false }
