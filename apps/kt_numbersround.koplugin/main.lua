-- Numbers Round: Reach the target from six numbers with + − × ÷, TV-quiz style. Easy to hard
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.numbersround = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("numbersround")
    local best = st:readSetting("best", 0)
    local large = st:readSetting("large", 1)
    local nums, target, avail, pick, op, hist, G
    local function solveBest(list)
        local bestv, beste = nil, nil
        local function rec(l)
            for _, it in ipairs(l) do
                if not bestv or math.abs(it.v - target) < math.abs(bestv - target) then bestv, beste = it.v, it.e end
            end
            if bestv == target then return true end
            for i = 1, #l do for j = 1, #l do if i ~= j then
                local a, b = l[i], l[j]
                local rest = {} for k = 1, #l do if k ~= i and k ~= j then rest[#rest + 1] = l[k] end end
                local cands = { { a.v + b.v, "(" .. a.e .. "+" .. b.e .. ")" }, { a.v * b.v, a.e .. "×" .. b.e } }
                if a.v > b.v then cands[#cands + 1] = { a.v - b.v, "(" .. a.e .. "−" .. b.e .. ")" } end
                if b.v > 0 and a.v % b.v == 0 then cands[#cands + 1] = { a.v / b.v, a.e .. "÷" .. b.e } end
                for _, cnd in ipairs(cands) do
                    if i < j or cnd[2]:find("[−÷]") then
                        rest[#rest + 1] = { v = cnd[1], e = cnd[2] }
                        if rec(rest) then return true end
                        rest[#rest] = nil
                    end
                end
            end end end
        end
        rec(list)
        return bestv, beste
    end
    local function newRound()
        local LARGE = K.shuffle({ 25, 50, 75, 100 })
        local small = {}
        for i = 1, 10 do small[#small + 1] = i; small[#small + 1] = i end
        K.shuffle(small)
        nums = {}
        for i = 1, large do nums[#nums + 1] = LARGE[i] end
        for i = 1, 6 - large do nums[#nums + 1] = small[i] end
        target = math.random(101, 999)
        avail = {} for i = 1, 6 do avail[i] = { v = nums[i] } end
        pick, op, hist = nil, nil, {}
    end
    local function closest() local b for _, a in ipairs(avail) do if a and (not b or math.abs(a.v - target) < math.abs(b - target)) then b = a.v end end return b end
    local function score() local d = math.abs((closest() or 0) - target); return d == 0 and 10 or (d <= 5 and 7 or (d <= 10 and 5 or 0)) end
    local function status() G.set(string.format("Target %d   closest %d   worth %d pts   (best %d)", target, closest() or 0, score(), best)) end
    local function paint(bb, x, y, w, h)
        K.rbox(bb, x + w / 2 - 220, y + 10, 440, 150, K.C.navy, K.BLACK, 3, 20)
        K.drawText(bb, tostring(target), 110, x + w / 2 - 220, y + 10, 440, 150, K.C.yellow, true)
        local cw = math.floor(w / 3) - 20
        for i = 1, 6 do
            local a = avail[i]
            local cx, cy = x + ((i - 1) % 3) * (cw + 30), y + 200 + math.floor((i - 1) / 3) * 190
            if a then
                K.rbox(bb, cx, cy, cw, 170, pick == i and K.C.lyellow or K.C.lblue, pick == i and K.C.orange or K.C.blue, pick == i and 7 or 3, 20)
                K.drawText(bb, tostring(a.v), 70, cx, cy, cw, 170, K.BLACK, true)
            end
        end
        local ops = { "+", "−", "×", "÷" }
        local ow = math.floor(w / 4)
        for i, o in ipairs(ops) do
            K.rbox(bb, x + (i - 1) * ow + 10, y + h - 190, ow - 20, 170, op == i and K.C.blue or K.WHITE, K.C.blue, 4, 20)
            K.drawText(bb, o, 90, x + (i - 1) * ow + 10, y + h - 190, ow - 20, 170, op == i and K.WHITE or K.C.blue, true)
        end
    end
    local function tap(tx, ty)
        if ty > G.bh - 200 then if pick then op = math.floor(tx / (G.bw / 4)) + 1; G.redraw() end return end
        local cw = math.floor(G.bw / 3) - 20
        if ty < 200 then return end
        local i = math.floor((ty - 200) / 190) * 3 + math.floor(tx / (cw + 30)) + 1
        if not avail[i] then return end
        if pick and op and i ~= pick then
            local a, b = avail[pick].v, avail[i].v
            local v
            if op == 1 then v = a + b elseif op == 2 then v = a - b elseif op == 3 then v = a * b elseif b ~= 0 and a % b == 0 then v = a / b end
            if not v or v <= 0 then G.set("Only positive whole numbers allowed"); return end
            hist[#hist + 1] = K.copy(avail)
            avail[i] = { v = v }; avail[pick] = false
            pick, op = nil, nil
        else pick, op = i, nil end
        status(); G.redraw()
    end
    newRound()
    G = K.game{ title = "Numbers Round", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Declare", bg = K.C.lgreen, callback = function()
            local s = score()
            local bv, be = solveBest((function() local l = {} for i = 1, 6 do l[i] = { v = nums[i], e = tostring(nums[i]) } end return l end)())
            if s > best then best = s; st:saveSetting("best", best); st:flush() end
            K.info(string.format("You got %d → %d points.\n\nBest possible: %d\n%s", closest() or 0, s, bv or 0, be or ""), 10)
            newRound(); status(); G.redraw(true) end },
          { text = "Undo", callback = function() local hh = table.remove(hist); if hh then avail = hh end pick, op = nil, nil; status(); G.redraw() end },
          { text = "Large: " .. large, callback = function() large = large % 4 + 1; st:saveSetting("large", large); st:flush(); G.buttons[1][3]:setText("Large: " .. large, G.buttons[1][3].width); newRound(); status(); G.redraw(true) end },
          { text = "New", callback = function() newRound(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_numbersround", is_doc_only = false }
