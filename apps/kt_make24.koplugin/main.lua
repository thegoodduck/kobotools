-- Make 24: Combine four numbers with + − × ÷ to make 24; timed-free levels and hints
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.make24 = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("make24")
    local solved = st:readSetting("solved", 0)
    local nums, avail, pick, op, hist, G
    local function solve(list)
        if #list == 1 then return math.abs(list[1].v - 24) < 1e-6 and list[1].e or nil end
        for i = 1, #list do for j = 1, #list do if i ~= j then
            local rest = {}
            for k = 1, #list do if k ~= i and k ~= j then rest[#rest + 1] = list[k] end end
            local a, b = list[i], list[j]
            local cands = { { a.v + b.v, "(" .. a.e .. "+" .. b.e .. ")" }, { a.v - b.v, "(" .. a.e .. "−" .. b.e .. ")" }, { a.v * b.v, a.e .. "×" .. b.e } }
            if math.abs(b.v) > 1e-9 then cands[#cands + 1] = { a.v / b.v, a.e .. "÷" .. b.e } end
            for _, c in ipairs(cands) do
                rest[#rest + 1] = { v = c[1], e = c[2] }
                local s = solve(rest)
                rest[#rest] = nil
                if s then return s end
            end
        end end end
    end
    local function newPuzzle()
        repeat
            nums = {} for i = 1, 4 do nums[i] = math.random(1, 13) end
            local l = {} for i = 1, 4 do l[i] = { v = nums[i], e = tostring(nums[i]) } end
            local s = solve(l)
        until s
        avail = {} for i = 1, 4 do avail[i] = { v = nums[i], s = tostring(nums[i]) } end
        pick, op, hist = nil, nil, {}
    end
    local function remaining() local n = 0 for _, a in ipairs(avail) do if a then n = n + 1 end end return n end
    local function status()
        local n = remaining()
        local last for _, a in ipairs(avail) do if a then last = a end end
        if n == 1 and math.abs(last.v - 24) < 1e-6 then G.set("24! Solved (" .. solved .. " total) → New")
        elseif n == 1 then G.set("Got " .. K.fmt(last.v, 3) .. ", not 24. Undo or Reset")
        else G.set("Tap a number, an operator, then another number   (solved " .. solved .. ")") end
    end
    local function paint(bb, x, y, w, h)
        local cw = math.floor(w / 2) - 30
        local ch = math.floor((h - 300) / 2) - 20
        for i = 1, 4 do
            local a = avail[i]
            local cx, cy = x + ((i - 1) % 2) * (cw + 60), y + math.floor((i - 1) / 2) * (ch + 30)
            if a then
                K.rbox(bb, cx, cy, cw, ch, pick == i and K.C.lyellow or K.LSEQ[i], pick == i and K.C.orange or K.BLACK, pick == i and 8 or 3, 30)
                K.drawText(bb, K.fmt(a.v, 3), #K.fmt(a.v, 3) > 3 and 80 or 140, cx, cy, cw, ch, K.BLACK, true)
            end
        end
        local oy = y + h - 260
        local ops = { "+", "−", "×", "÷" }
        local ow = math.floor(w / 4)
        for i, o in ipairs(ops) do
            K.rbox(bb, x + (i - 1) * ow + 10, oy, ow - 20, 200, op == i and K.C.blue or K.WHITE, K.C.blue, 4, 30)
            K.drawText(bb, o, 110, x + (i - 1) * ow + 10, oy, ow - 20, 200, op == i and K.WHITE or K.C.blue, true)
        end
    end
    local function tap(tx, ty)
        local oy = G.bh - 260
        if ty >= oy then
            if pick then op = math.floor(tx / (G.bw / 4)) + 1 end
            status(); G.redraw(); return
        end
        local cw = math.floor(G.bw / 2) - 30
        local ch = math.floor((G.bh - 300) / 2) - 20
        local i = math.floor(ty / (ch + 30)) * 2 + math.floor(tx / (cw + 60)) + 1
        if not avail[i] then return end
        if pick and op and i ~= pick then
            local a, b = avail[pick], avail[i]
            local v
            if op == 1 then v = a.v + b.v elseif op == 2 then v = a.v - b.v elseif op == 3 then v = a.v * b.v else if b.v == 0 then return end v = a.v / b.v end
            hist[#hist + 1] = K.copy(avail)
            avail[i] = { v = v }
            avail[pick] = false
            pick, op = nil, nil
            if remaining() == 1 and math.abs(v - 24) < 1e-6 then solved = solved + 1; st:saveSetting("solved", solved); st:flush() end
        else pick, op = i, nil end
        status(); G.redraw()
    end
    newPuzzle()
    G = K.game{ title = "Make 24", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() newPuzzle(); status(); G.redraw(true) end },
          { text = "Undo", callback = function() local hh = table.remove(hist); if hh then avail = hh end pick, op = nil, nil; status(); G.redraw() end },
          { text = "Reset", callback = function() avail = {} for i = 1, 4 do avail[i] = { v = nums[i] } end hist = {}; pick, op = nil, nil; status(); G.redraw() end },
          { text = "Solution", callback = function() local l = {} for i = 1, 4 do l[i] = { v = nums[i], e = tostring(nums[i]) } end K.info("One solution:\n" .. (solve(l) or "?") .. " = 24", 8) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_make24", is_doc_only = false }
