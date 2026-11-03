-- Blood Pressure: Log readings with colour categories (normal to crisis), averages and a trend chart
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bloodpressure = function(on_close)
    local K = require("ktkit")
    local st = K.settings("bloodpressure")
    local logs = st:readSetting("logs") or {}
    local G
    local function cat(s, d)
        if s >= 180 or d >= 120 then return "Crisis", K.C.purple end
        if s >= 140 or d >= 90 then return "High stage 2", K.C.red end
        if s >= 130 or d >= 80 then return "High stage 1", K.C.orange end
        if s >= 120 then return "Elevated", K.C.yellow end
        if s < 90 or d < 60 then return "Low", K.C.blue end
        return "Normal", K.C.green
    end
    local function save() st:saveSetting("logs", logs); st:flush() end
    local function paint(bb, x, y, w, h)
        if #logs == 0 then K.drawText(bb, "No readings yet — tap Add reading", 32, x, y, w, h / 2, K.GRAY) end
        local n = math.min(#logs, 30)
        local first = #logs - n + 1
        local ch = math.floor(h * 0.42)
        local cx, cy, cw = x + 70, y + 20, w - 100
        -- category bands
        local function py(v) return cy + ch - (v - 50) / (200 - 50) * ch end
        local bands = { { 50, 90, K.C.lblue }, { 90, 120, K.C.lgreen }, { 120, 130, K.C.lyellow }, { 130, 140, K.C.lorange }, { 140, 180, K.C.lred }, { 180, 200, K.C.lpurple } }
        for _, b in ipairs(bands) do K.fill(bb, cx, py(b[2]), cw, py(b[1]) - py(b[2]), b[3]) end
        for v = 60, 200, 20 do K.drawTextL(bb, tostring(v), 18, x + 10, py(v) - 12, K.DARK) end
        if n > 0 then
            local function px(i) return cx + (n == 1 and cw / 2 or (i - first) / (n - 1) * cw) end
            for i = first, #logs do
                local l = logs[i]
                if i > first then
                    K.line(bb, px(i - 1), py(logs[i - 1].s), px(i), py(l.s), 4, K.C.red)
                    K.line(bb, px(i - 1), py(logs[i - 1].d), px(i), py(l.d), 4, K.C.blue)
                end
                K.circle(bb, px(i), py(l.s), 7, K.C.red); K.circle(bb, px(i), py(l.d), 7, K.C.blue)
            end
        end
        K.border(bb, cx, cy, cw, ch, 2, K.GRAY)
        K.drawTextL(bb, "systolic (red) · diastolic (blue) · last " .. n .. " readings", 20, cx, cy + ch + 4, K.DARK)
        local ty = cy + ch + 40
        if n > 0 then
            local ss, sd, k = 0, 0, 0
            for i = math.max(1, #logs - 6), #logs do ss = ss + logs[i].s; sd = sd + logs[i].d; k = k + 1 end
            local as, ad = math.floor(ss / k + 0.5), math.floor(sd / k + 0.5)
            local cn, cc = cat(as, ad)
            K.rrect(bb, x + 20, ty, w - 40, 70, cc, 14)
            K.drawText(bb, string.format("Average of last %d: %d/%d — %s", k, as, ad, cn), 30, x + 20, ty, w - 40, 70, cn == "Elevated" and K.BLACK or K.WHITE, true)
            ty = ty + 90
            for i = #logs, math.max(1, #logs - 7), -1 do
                local l = logs[i]
                local name, c = cat(l.s, l.d)
                K.rrect(bb, x + 20, ty + 8, 24, 24, c, 12)
                K.drawTextL(bb, string.format("%s   %d/%d   pulse %s", l.t, l.s, l.d, l.p and tostring(l.p) or "–"), 24, x + 56, ty, K.BLACK)
                K.drawTextL(bb, name, 24, x + w - 20 - K.textWidth(name, 24), ty, c, true)
                ty = ty + 40
                if ty > y + h - 40 then break end
            end
        end
    end
    G = K.game{ title = "Blood Pressure", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Add reading", callback = function()
              K.form("New reading", { { "Systolic (top)", "", num = true }, { "Diastolic (bottom)", "", num = true }, { "Pulse (optional)", "", num = true } }, function(v)
                  local s, d = tonumber(v[1]), tonumber(v[2])
                  if not s or not d then K.info("Enter both numbers.") return end
                  logs[#logs + 1] = { t = os.date("%m-%d %H:%M"), s = s, d = d, p = tonumber(v[3]) }
                  save(); G.redraw()
              end)
          end },
          { text = "Undo last", callback = function() if #logs > 0 then K.confirm("Delete the last reading?", function() table.remove(logs); save(); G.redraw() end, "Delete") end end },
          { text = "Categories", callback = function() K.viewer("Blood pressure categories", "Normal: below 120 / 80\nElevated: 120–129 / below 80\nHigh stage 1: 130–139 or 80–89\nHigh stage 2: 140+ or 90+\nCrisis: 180+ or 120+ — seek care\nLow: below 90 / 60\n\n(American Heart Association categories. This log is not medical advice.)") end } } } }
    G.set(#logs .. " readings logged"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bloodpressure", is_doc_only = false }
