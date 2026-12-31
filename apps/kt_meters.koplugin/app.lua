-- Meter Readings: Log electricity, gas and water meter readings; see daily use and costs as colour charts
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local st = K.settings("meters")
    local s = st:readSetting("s") or { kind = 1, logs = { {}, {}, {} }, price = { 0.15, 0.40, 2.5 } }
    local KINDS = { { "Electricity", "kWh", K.C.orange }, { "Gas", "m³", K.C.red }, { "Water", "m³", K.C.blue } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local TAB = 90
    local function paint(bb, x, y, w, h)
        local k = KINDS[s.kind]
        local log = s.logs[s.kind]
        table.sort(log, function(a, b) return a.d < b.d end)
        -- tabs: one per meter, tap to switch
        local tw = math.floor(w / 3)
        for i, kd in ipairs(KINDS) do
            local on = i == s.kind
            K.rbox(bb, x + (i - 1) * tw + 8, y + 6, tw - 16, TAB - 16, on and kd[3] or K.WHITE, kd[3], 3, 16)
            K.drawText(bb, kd[1] .. " (" .. #s.logs[i] .. ")", 28, x + (i - 1) * tw + 8, y + 6, tw - 16, TAB - 16, on and K.WHITE or kd[3], true)
        end
        y = y + TAB; h = h - TAB
        if #log < 2 then
            K.rbox(bb, x + 30, y + 30, w - 60, 200, K.GRAY_E, k[3], 2, 20)
            K.drawWrapped(bb, (#log == 0 and "No " .. k[1]:lower() .. " readings yet." or "One reading so far — add another in a few days.")
                .. "\n\nTap  ＋ Reading  and type the number on the meter. With two or more readings you get daily use, a chart and the monthly cost.",
                28, x + 60, y + 60, w - 120, K.BLACK)
            if #log == 1 then K.drawText(bb, string.format("%s  %s %s", log[1].d, K.fmt(log[1].v, 1), k[2]), 30, x, y + 260, w, 50, K.BLACK, true) end
            return
        end
        local per = {}
        local from = math.max(2, #log - 11)   -- the last 12 intervals fit the chart
        for i = from, #log do
            local days = math.max(1, K.dayNum(log[i].d) - K.dayNum(log[i - 1].d))
            per[#per + 1] = { log[i].d:sub(6), math.max(0, (log[i].v - log[i - 1].v) / days) }
        end
        local chH = math.floor(h * 0.40)
        K.drawTextL(bb, k[2] .. " per day", 24, x + 24, y + 6, K.DARK)
        K.bars(bb, x + 20, y + 40, w - 40, chH, per, { k[3] }, function(v) return K.fmt(v, 1) end)
        local total = log[#log].v - log[1].v
        local days = math.max(1, K.dayNum(log[#log].d) - K.dayNum(log[1].d))
        local avg = total / days
        local ty = y + 60 + chH
        K.rbox(bb, x + 20, ty, w - 40, 200, K.GRAY_E, k[3], 2, 16)
        K.drawText(bb, string.format("%s %s / day", K.fmt(avg, 2), k[2]), 44, x + 20, ty + 10, w - 40, 70, K.BLACK, true)
        K.drawText(bb, string.format("≈ %s %s a month · ≈ %s a month", K.fmt(avg * 30.4, 0), k[2], K.fmt(avg * 30.4 * s.price[s.kind], 2)), 28, x + 20, ty + 80, w - 40, 50, K.C.green, true)
        K.drawText(bb, string.format("over %d days at %s per %s", days, K.fmt(s.price[s.kind], 2), k[2]), 24, x + 20, ty + 130, w - 40, 50, K.DARK)
        -- recent readings, newest first
        local ly = ty + 220
        K.drawTextL(bb, "Recent readings", 26, x + 24, ly, K.BLACK, true)
        local rows = math.max(0, math.floor((y + h - ly - 50) / 44))
        for i = 0, math.min(rows, #log) - 1 do
            local e = log[#log - i]
            local prev = log[#log - i - 1]
            local d = prev and string.format("+%s in %d d", K.fmt(e.v - prev.v, 1), math.max(1, K.dayNum(e.d) - K.dayNum(prev.d))) or "first"
            K.drawTextL(bb, e.d, 26, x + 30, ly + 44 + i * 44, K.BLACK)
            K.drawTextL(bb, K.fmt(e.v, 1) .. " " .. k[2], 26, x + 260, ly + 44 + i * 44, K.BLACK, true)
            K.drawTextL(bb, d, 24, x + 560, ly + 46 + i * 44, prev and e.v < prev.v and K.C.red or K.DARK)
        end
    end
    local function tap(tx, ty)
        if ty < TAB then
            local i = math.floor(tx / (G.bw / 3)) + 1
            if i >= 1 and i <= 3 and i ~= s.kind then s.kind = i; save(); G.redraw(true) end
        end
    end
    G = K.game{ title = "Meter Readings", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "History", callback = function()
              local k, log, out = KINDS[s.kind], s.logs[s.kind], {}
              for i = #log, 1, -1 do
                  local e, p = log[i], log[i - 1]
                  out[#out + 1] = string.format("%s   %s %s%s", e.d, K.fmt(e.v, 1), k[2],
                      p and string.format("   (+%s in %d d)", K.fmt(e.v - p.v, 1), math.max(1, K.dayNum(e.d) - K.dayNum(p.d))) or "")
              end
              K.viewer(k[1] .. " readings", #out > 0 and table.concat(out, "\n") or "No readings yet.")
          end },
          { text = "＋ Reading", callback = function() K.form(KINDS[s.kind][1] .. " reading", { { "Meter value", "", num = true }, { "Date", K.today() } }, function(v)
              local val = typed(v[1], "Meter value"); if not val then return end
              table.insert(s.logs[s.kind], { v = val, d = K.dayNum(v[2]) and v[2] or K.today() }); save(); G.redraw()
          end) end },
          { text = "Price…", callback = function() K.input("Price per " .. KINDS[s.kind][2], "", function(t) local p = typed(t, "Price"); if p then s.price[s.kind] = p; save(); G.redraw() end end, tostring(s.price[s.kind]), true) end },
          { text = "Delete latest", callback = function()
              local log = s.logs[s.kind]
              if #log == 0 then return end
              local e = log[#log]
              K.confirm(string.format("Delete the %s reading of %s on %s?", KINDS[s.kind][1]:lower(), K.fmt(e.v, 1), e.d), function()
                  table.remove(log); save(); G.redraw(true) end, "Delete")
          end } } } }
    G.set("Tap a tab to switch meter · read it weekly"); G.show()
end
