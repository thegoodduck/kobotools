-- Freelance Hours: Log hours per client, see monthly earnings as colour bars, and produce an invoice summary
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.freelance = function(on_close)
    local K = require("ktkit")
    local st = K.settings("freelance")
    local clients = st:readSetting("clients") or { { name = "Acme Co", rate = 60 }, { name = "Blue Studio", rate = 45 } }
    local logs = st:readSetting("logs") or {}
    local cur = os.date("%Y-%m")
    local G
    local function save() st:saveSetting("clients", clients); st:saveSetting("logs", logs); st:flush() end
    local function monthStats(ym)
        local per = {}
        for _, l in ipairs(logs) do if l.d:sub(1, 7) == ym then per[l.c] = (per[l.c] or 0) + l.h end end
        return per
    end
    local function rateOf(name) for _, c in ipairs(clients) do if c.name == name then return c.rate end end return 0 end
    local function shift(ym, n) local y, m = ym:match("(%d+)-(%d+)"); local t = os.time{ year = tonumber(y), month = tonumber(m) + n, day = 1, hour = 12 }; return os.date("%Y-%m", t) end
    local function paint(bb, x, y, w, h)
        local per = monthStats(cur)
        local y0, m0 = cur:match("(%d+)-(%d+)")
        K.drawText(bb, os.date("%B %Y", os.time{ year = tonumber(y0), month = tonumber(m0), day = 1, hour = 12 }), 34, x, y + 4, w, 46, K.C.navy, true)
        local th, ta = 0, 0
        local vals = {}
        for i, c in ipairs(clients) do
            local hrs = per[c.name] or 0
            th = th + hrs; ta = ta + hrs * c.rate
            vals[#vals + 1] = { c.name:sub(1, 10), hrs * c.rate }
        end
        K.drawText(bb, string.format("%s hours · %s earned", K.fmt(th, 2), K.fmt(ta, 2)), 30, x, y + 52, w, 40, K.C.green, true)
        K.bars(bb, x + 20, y + 100, w - 40, math.floor(h * 0.4), vals, K.SEQ, function(v) return K.fmt(v, 0) end)
        -- last six months trend
        local trend = {}
        for k = -5, 0 do
            local ym = shift(cur, k)
            local p = monthStats(ym)
            local sum = 0
            for name, hrs in pairs(p) do sum = sum + hrs * rateOf(name) end
            trend[#trend + 1] = sum
        end
        local ty = y + 120 + math.floor(h * 0.4)
        K.drawTextL(bb, "Last 6 months", 22, x + 20, ty, K.DARK, true)
        K.lineChart(bb, x + 20, ty + 30, w - 40, h - (ty - y) - 50, trend, K.C.green, function(v) return K.fmt(v, 0) end)
    end
    local function logHours()
        local names = {}
        for i, c in ipairs(clients) do names[i] = c.name .. " (" .. K.fmt(c.rate, 2) .. "/h)" end
        K.choose("Client", names, function(i)
            K.form("Hours for " .. clients[i].name, { { "Hours", "1", num = true }, { "Date (YYYY-MM-DD)", K.today() }, { "Note", "" } }, function(v)
                local hrs = tonumber(v[1])
                if not hrs or hrs <= 0 or not K.dayNum(v[2]) then K.info("Enter hours and a date.") return end
                logs[#logs + 1] = { c = clients[i].name, h = hrs, d = v[2], n = v[3] }
                save(); G.redraw()
            end)
        end)
    end
    G = K.game{ title = "Freelance Hours", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "+ Log hours", callback = logHours },
          { text = "◀ Month", callback = function() cur = shift(cur, -1); G.redraw() end }, { text = "Month ▶", callback = function() cur = shift(cur, 1); G.redraw() end } },
        { { text = "Clients…", callback = function()
              local o = {}
              for i, c in ipairs(clients) do o[i] = c.name .. " — " .. K.fmt(c.rate, 2) .. "/h" end
              o[#o + 1] = "＋ New client"
              K.choose("Clients", o, function(i)
                  local c = clients[i] or { name = "", rate = 50 }
                  K.form(clients[i] and "Edit client" or "New client", { { "Name", c.name }, { "Hourly rate", c.rate, num = true } }, function(v) if v[1] ~= "" then c.name = v[1]; c.rate = tonumber(v[2]) or 0; if not clients[i] then clients[#clients + 1] = c end save(); G.redraw() end end)
              end)
          end },
          { text = "Invoice", callback = function()
              local names = {}
              for i, c in ipairs(clients) do names[i] = c.name end
              K.choose("Invoice for", names, function(i)
                  local c = clients[i]
                  local lines, total, hrs = {}, 0, 0
                  for _, l in ipairs(logs) do if l.c == c.name and l.d:sub(1, 7) == cur then lines[#lines + 1] = string.format("%s  %5s h  %s", l.d, K.fmt(l.h, 2), l.n or ""); hrs = hrs + l.h end end
                  total = hrs * c.rate
                  K.viewer("Invoice " .. cur, string.format("INVOICE — %s\nClient: %s\n\n%s\n\nTotal hours: %s\nRate: %s per hour\nAmount due: %s", cur, c.name, #lines > 0 and table.concat(lines, "\n") or "(no hours logged)", K.fmt(hrs, 2), K.fmt(c.rate, 2), K.fmt(total, 2)), { mono = true })
              end)
          end },
          { text = "Entries", callback = function()
              local t = {}
              for k = #logs, 1, -1 do local l = logs[k]; if l.d:sub(1, 7) == cur then t[#t + 1] = string.format("%s  %s  %s h  %s", l.d, l.c, K.fmt(l.h, 2), l.n or "") end end
              K.viewer("Entries " .. cur, #t > 0 and table.concat(t, "\n") or "No entries this month.")
          end } } } }
    G.set("Log time as you work"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_freelance", is_doc_only = false }
