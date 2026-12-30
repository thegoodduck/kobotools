-- Lift Log: Strength training log: sets of weight × reps per exercise, estimated one-rep max and progress charts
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
    local st = K.settings("liftlog")
    local s = st:readSetting("s") or { ex = { "Squat", "Bench press", "Deadlift", "Overhead press", "Row" }, cur = 1, sets = {} }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function e1rm(wt, reps) return wt * (1 + reps / 30) end
    local function paint(bb, x, y, w, h)
        local name = s.ex[s.cur]
        K.drawText(bb, name, 38, x, y + 6, w, 50, K.C.red, true)
        local list = {}
        for _, e in ipairs(s.sets) do if e.ex == name then list[#list + 1] = e end end
        local byDay = {}
        for _, e in ipairs(list) do local v = e1rm(e.w, e.r); if not byDay[e.d] or v > byDay[e.d] then byDay[e.d] = v end end
        local days = {}
        for d in pairs(byDay) do days[#days + 1] = d end
        table.sort(days)
        local pts = {}
        for _, d in ipairs(days) do pts[#pts + 1] = byDay[d] end
        K.lineChart(bb, x + 10, y + 70, w - 20, math.floor(h * 0.4), pts, K.C.red, function(v) return K.fmt(v, 0) end)
        K.drawTextL(bb, "Estimated one-rep max per session", 20, x + 60, y + 74 + math.floor(h * 0.4), K.DARK)
        local best = 0
        for _, v in pairs(byDay) do best = math.max(best, v) end
        local ty = y + 110 + math.floor(h * 0.4)
        K.drawText(bb, "Best e1RM " .. K.fmt(best, 1) .. " · " .. #list .. " sets logged", 28, x, ty, w, 40, K.C.navy, true)
        for i = #list, math.max(1, #list - 7), -1 do
            local e = list[i]
            local yy = ty + 50 + (#list - i) * 38
            K.drawTextL(bb, string.format("%s   %s × %d   (e1RM %s)", e.d, K.fmt(e.w, 1), e.r, K.fmt(e1rm(e.w, e.r), 0)), 24, x + 40, yy, K.BLACK)
        end
    end
    G = K.game{ title = "Lift Log", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Exercise…", callback = function() local o = {} for i, e in ipairs(s.ex) do o[i] = e end o[#o + 1] = "＋ New exercise" K.choose("Exercise", o, function(i) if s.ex[i] then s.cur = i; save(); G.redraw() else K.input("New exercise", "", function(t) if t ~= "" then s.ex[#s.ex + 1] = t; s.cur = #s.ex; save(); G.redraw() end end) end end) end },
          { text = "＋ Set", callback = function() K.form("Set of " .. s.ex[s.cur], { { "Weight", "", num = true }, { "Reps", 5, num = true } }, function(v)
              local wt, bad = typed(v[1], "Weight"); if bad then return end
              local r, bad2 = typed(v[2], "Reps", true); if bad2 then return end
              r = r or 0
              if wt and r > 0 then s.sets[#s.sets + 1] = { ex = s.ex[s.cur], w = wt, r = r, d = K.today() }; save(); G.redraw() end
          end) end },
          { text = "Undo", callback = function() for i = #s.sets, 1, -1 do if s.sets[i].ex == s.ex[s.cur] then table.remove(s.sets, i); break end end save(); G.redraw() end },
          { text = "Plates…", callback = function() K.input("Target bar weight (kg, 20 kg bar)", "", function(t)
              local wt = typed(t, "Target bar weight"); if not wt then return end
              if wt < 20 then K.info("The bar alone weighs 20 kg.") return end
              local per = (wt - 20) / 2
              local out = {}
              for _, p in ipairs({ 25, 20, 15, 10, 5, 2.5, 1.25 }) do while per >= p - 1e-9 do out[#out + 1] = p; per = per - p end end
              K.viewer("Plates per side", #out > 0 and (table.concat(out, " + ") .. " kg on each side" .. (per > 0.01 and ("\n(" .. K.fmt(per, 2) .. " kg short)") or "")) or "Just the bar.")
          end, "", true) end } } } }
    G.set("e1RM uses the Epley formula: weight × (1 + reps/30)"); G.show()
end
