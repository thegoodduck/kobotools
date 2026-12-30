-- Pros & Cons: Weigh a decision: weighted pros vs cons with a colour balance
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
    local st = K.settings("proscons")
    local d = st:readSetting("d") or { q = "Should I…?", pros = {}, cons = {} }
    local G
    local function save() st:saveSetting("d", d); st:flush() end
    local function total(l) local s = 0 for _, e in ipairs(l) do s = s + (e.w or 1) end return s end
    local function paint(bb, x, y, w, h)
        K.drawText(bb, d.q, 40, x, y, w, 60, K.BLACK, true)
        local cw = math.floor(w / 2)
        for side = 1, 2 do
            local list = side == 1 and d.pros or d.cons
            local col = side == 1 and K.C.green or K.C.red
            local lx = x + (side - 1) * cw
            K.rbox(bb, lx + 6, y + 80, cw - 12, h - 260, side == 1 and K.C.lgreen or K.C.lred, col, 3, 16)
            K.drawText(bb, (side == 1 and "PROS " or "CONS ") .. total(list), 36, lx, y + 90, cw, 50, col, true)
            for i, e in ipairs(list) do
                if 150 + i * 50 > h - 200 then break end
                K.drawTextL(bb, string.rep("●", e.w or 1) .. " " .. e.t, 26, lx + 20, y + 100 + i * 50, K.BLACK)
            end
        end
        local p, c = total(d.pros), total(d.cons)
        local by = y + h - 150
        K.fill(bb, x, by, w, 60, K.GRAY_E)
        if p + c > 0 then K.fill(bb, x, by, math.floor(w * p / (p + c)), 60, K.C.green); K.fill(bb, x + math.floor(w * p / (p + c)), by, w - math.floor(w * p / (p + c)), 60, K.C.red) end
        K.drawText(bb, p > c and "Leaning YES" or (c > p and "Leaning NO" or "Balanced"), 40, x, by + 70, w, 60, p > c and K.C.green or (c > p and K.C.red or K.DARK), true)
    end
    local function add(side)
        K.form(side == 1 and "Add a pro" or "Add a con", { { "Reason", "" }, { "Weight 1-5", 2, num = true } }, function(v)
            if v[1] == "" then return end
            local w, bad = typed(v[2], "Weight 1-5", true); if bad then return end
            table.insert(side == 1 and d.pros or d.cons, { t = v[1], w = K.clamp(w or 1, 1, 5) }); save(); G.redraw()
        end)
    end
    G = K.game{ title = "Pros & Cons", color = K.C.green, paint = paint, on_close = on_close,
        tap = function(tx, ty)
            local side = tx < G.bw / 2 and 1 or 2
            local list = side == 1 and d.pros or d.cons
            local i = math.floor((ty - 100) / 50)
            if list[i] then K.confirm("Remove “" .. list[i].t .. "”?", function() table.remove(list, i); save(); G.redraw() end) end
        end,
        rows = { { { text = "＋ Pro", bg = K.C.lgreen, callback = function() add(1) end }, { text = "＋ Con", bg = K.C.lred, callback = function() add(2) end },
            { text = "Question…", callback = function() K.input("What are you deciding?", "", function(t) d.q = t; save(); G.redraw() end, d.q) end },
            { text = "Clear", callback = function() K.confirm("Start over?", function() d = { q = "Should I…?", pros = {}, cons = {} }; save(); G.redraw(true) end) end } } } }
    G.set("Tap an item to remove it"); G.show()
end
