-- OKRs: Objectives and key results: set goals with measurable key results and watch the progress bars fill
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
    local st = K.settings("okrs")
    local objs = st:readSetting("objs") or { { name = "Read more", krs = { { n = "Books finished", cur = 3, target = 12 }, { n = "Minutes per day", cur = 15, target = 30 } } } }
    local G
    local function save() st:saveSetting("objs", objs); st:flush() end
    local function pct(kr) return math.max(0, math.min(1, (kr.cur or 0) / math.max(1e-9, kr.target or 1))) end
    local function objPct(o) if #o.krs == 0 then return 0 end local s = 0 for _, k in ipairs(o.krs) do s = s + pct(k) end return s / #o.krs end
    local layout
    local function paint(bb, x, y, w, h)
        layout = {}
        local yy = y + 10
        for oi, o in ipairs(objs) do
            local c = K.SEQ[(oi - 1) % #K.SEQ + 1]
            local p = objPct(o)
            if yy + 70 > y + h then break end
            K.rrect(bb, x + 14, yy, w - 28, 60, c, 14)
            K.drawTextL(bb, o.name, 28, x + 30, yy + 12, K.WHITE, true)
            local t = math.floor(p * 100 + 0.5) .. "%"
            K.drawTextL(bb, t, 28, x + w - 40 - K.textWidth(t, 28, true), yy + 12, K.WHITE, true)
            layout[#layout + 1] = { yy, yy + 60, oi }
            yy = yy + 70
            for ki, kr in ipairs(o.krs) do
                if yy + 60 > y + h then break end
                K.drawTextL(bb, kr.n, 22, x + 40, yy, K.BLACK)
                local v = K.fmt(kr.cur, 1) .. " / " .. K.fmt(kr.target, 1)
                K.drawTextL(bb, v, 20, x + w - 40 - K.textWidth(v, 20), yy, K.DARK)
                K.rrect(bb, x + 40, yy + 30, w - 80, 16, K.LIGHT, 8)
                K.rrect(bb, x + 40, yy + 30, math.max(16, math.floor((w - 80) * pct(kr))), 16, pct(kr) >= 1 and K.C.green or c, 8)
                layout[#layout + 1] = { yy, yy + 56, oi, ki }
                yy = yy + 60
            end
            yy = yy + 16
        end
    end
    local function tap(tx, ty)
        for _, l in ipairs(layout or {}) do
            if ty >= l[1] and ty < l[2] then
                local o = objs[l[3]]
                if l[4] then
                    local kr = o.krs[l[4]]
                    K.form(kr.n, { { "Current value", kr.cur, num = true }, { "Target", kr.target, num = true }, { "Name (blank = delete)", kr.n } }, function(v)
                        local cur, bad = typed(v[1], "Current value"); if bad then return end
                        local target, bad2 = typed(v[2], "Target"); if bad2 then return end
                        if v[3] == "" then table.remove(o.krs, l[4]) else kr.cur, kr.target, kr.n = cur or kr.cur, target or kr.target, v[3] end
                        save(); G.redraw()
                    end)
                else
                    K.choose(o.name, { "＋ Add key result", "Rename", "Delete objective" }, function(j)
                        if j == 1 then K.form("New key result", { { "Key result", "" }, { "Target", 10, num = true }, { "Current", 0, num = true } }, function(v) local target, bad = typed(v[2], "Target"); if bad then return end local cur, bad2 = typed(v[3], "Current"); if bad2 then return end if v[1] ~= "" then o.krs[#o.krs + 1] = { n = v[1], target = target or 10, cur = cur or 0 }; save(); G.redraw() end end)
                        elseif j == 2 then K.input("Objective", "", function(t) if t ~= "" then o.name = t; save(); G.redraw() end end, o.name)
                        else K.confirm("Delete \"" .. o.name .. "\"?", function() table.remove(objs, l[3]); save(); G.redraw() end, "Delete") end
                    end)
                end
                return
            end
        end
    end
    G = K.game{ title = "OKRs", color = K.C.indigo or K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Objective", callback = function() K.input("New objective", "an inspiring, qualitative goal", function(t) if t ~= "" then objs[#objs + 1] = { name = t, krs = {} }; save(); G.redraw() end end) end },
          { text = "Summary", callback = function() local t = {} for _, o in ipairs(objs) do t[#t + 1] = string.format("%s — %d%%", o.name, math.floor(objPct(o) * 100 + 0.5)); for _, k in ipairs(o.krs) do t[#t + 1] = string.format("   • %s: %s / %s", k.n, K.fmt(k.cur, 1), K.fmt(k.target, 1)) end end K.viewer("OKR summary", #t > 0 and table.concat(t, "\n") or "No objectives yet.") end } } } }
    G.set("Tap an objective or key result to edit it"); G.show()
end
