-- Sorting Visualiser: Watch bubble, insertion, selection, quick and merge sort step by step in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sorting = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local ALGOS = { "Bubble sort", "Insertion sort", "Selection sort", "Quicksort", "Merge sort" }
    local st = K.settings("sorting")
    local algo = st:readSetting("algo", 1)
    local N = 28
    local steps, si, base, running
    local G
    local function record(a)
        local out = {}
        local cmp, sw = 0, 0
        local done = {}
        local function snap(hl, kind) local c = {} for i = 1, #a do c[i] = a[i] end local d = {} for k in pairs(done) do d[k] = true end out[#out + 1] = { arr = c, hl = hl, kind = kind, cmp = cmp, sw = sw, done = d } end
        local n = #a
        if algo == 1 then
            for i = n, 2, -1 do
                for j = 1, i - 1 do
                    cmp = cmp + 1; snap({ j, j + 1 }, "cmp")
                    if a[j] > a[j + 1] then a[j], a[j + 1] = a[j + 1], a[j]; sw = sw + 1; snap({ j, j + 1 }, "swap") end
                end
                done[i] = true
            end
            done[1] = true
        elseif algo == 2 then
            for i = 2, n do
                local j = i
                while j > 1 do
                    cmp = cmp + 1; snap({ j - 1, j }, "cmp")
                    if a[j - 1] > a[j] then a[j - 1], a[j] = a[j], a[j - 1]; sw = sw + 1; snap({ j - 1, j }, "swap"); j = j - 1 else break end
                end
            end
            for i = 1, n do done[i] = true end
        elseif algo == 3 then
            for i = 1, n - 1 do
                local m = i
                for j = i + 1, n do cmp = cmp + 1; snap({ m, j }, "cmp"); if a[j] < a[m] then m = j end end
                if m ~= i then a[i], a[m] = a[m], a[i]; sw = sw + 1; snap({ i, m }, "swap") end
                done[i] = true
            end
            done[n] = true
        elseif algo == 4 then
            local function qs(lo, hi)
                if lo >= hi then if lo == hi then done[lo] = true end return end
                local p = a[hi]
                local i = lo
                for j = lo, hi - 1 do
                    cmp = cmp + 1; snap({ j, hi }, "cmp")
                    if a[j] < p then a[i], a[j] = a[j], a[i]; sw = sw + 1; snap({ i, j }, "swap"); i = i + 1 end
                end
                a[i], a[hi] = a[hi], a[i]; sw = sw + 1; snap({ i, hi }, "swap")
                done[i] = true
                qs(lo, i - 1); qs(i + 1, hi)
            end
            qs(1, n)
        else
            local width = 1
            while width < n do
                for lo = 1, n, 2 * width do
                    local mid, hi = math.min(lo + width - 1, n), math.min(lo + 2 * width - 1, n)
                    local L, R = {}, {}
                    for k = lo, mid do L[#L + 1] = a[k] end
                    for k = mid + 1, hi do R[#R + 1] = a[k] end
                    local i, j, k = 1, 1, lo
                    while i <= #L or j <= #R do
                        if j > #R or (i <= #L and L[i] <= R[j]) then a[k] = L[i]; i = i + 1 else a[k] = R[j]; j = j + 1 end
                        cmp = cmp + 1; sw = sw + 1; snap({ k }, "swap")
                        k = k + 1
                    end
                end
                width = width * 2
            end
            for i = 1, n do done[i] = true end
        end
        snap({}, "done")
        return out
    end
    local function newArray()
        base = {}
        for i = 1, N do base[i] = math.random(5, 100) end
        local a = {}
        for i = 1, N do a[i] = base[i] end
        steps = record(a); si = 1; running = false
    end
    local function status()
        local s = steps[si]
        G.set(string.format("%s · step %d/%d · comparisons %d · writes/swaps %d%s", ALGOS[algo], si, #steps, s.cmp, s.sw, s.kind == "done" and " · sorted ✓" or ""))
    end
    local function paint(bb, x, y, w, h)
        local s = steps[si]
        local bw = (w - 40) / N
        local hl = {}
        for _, i in ipairs(s.hl) do hl[i] = true end
        for i, v in ipairs(s.arr) do
            local bh = math.floor((h - 60) * v / 100)
            local col = K.C.lblue
            if s.done[i] or s.kind == "done" then col = K.C.green end
            if hl[i] then col = s.kind == "swap" and K.C.red or K.C.orange end
            K.fill(bb, x + 20 + (i - 1) * bw + 2, y + h - 20 - bh, bw - 4, bh, col)
        end
        K.drawTextL(bb, "orange = comparing   red = swapping   green = in place", 22, x + 20, y + 8, K.DARK)
    end
    local function step(n) si = math.min(#steps, si + n); status(); G.redraw() end
    local function tick()
        if not running then return end
        if si >= #steps then running = false; K.setBtn(G.buttons[1][3], "Run ▶"); status(); return end
        step(math.max(1, math.floor(#steps / 60)))
        UIManager:scheduleIn(1, tick)
    end
    newArray()
    G = K.game{ title = "Sorting Visualiser", color = K.C.teal, paint = paint, on_close = on_close, on_exit = function() running = false end, rows = {
        { { text = "Step", callback = function() step(1) end }, { text = "×10", callback = function() step(10) end },
          { text = "Run ▶", callback = function() running = not running; K.setBtn(G.buttons[1][3], running and "Pause" or "Run ▶"); if running then tick() end end },
          { text = "End", callback = function() si = #steps; status(); G.redraw() end } },
        { { text = "Algorithm…", callback = function() K.choose("Algorithm", ALGOS, function(i) algo = i; st:saveSetting("algo", i); st:flush(); local a = {} for k = 1, N do a[k] = base[k] end steps = record(a); si = 1; running = false; status(); G.redraw(true) end) end },
          { text = "Shuffle", callback = function() newArray(); status(); G.redraw(true) end },
          { text = "Same data", callback = function() si = 1; status(); G.redraw() end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sorting", is_doc_only = false }
