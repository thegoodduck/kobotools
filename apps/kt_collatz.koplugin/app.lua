-- Collatz Explorer: The 3n+1 problem: follow any number down to 1 and compare how long the journeys are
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
    local st = K.settings("collatz")
    local n = st:readSetting("n", 27)
    local G
    local function seq(v) local s = { v } while v ~= 1 and #s < 2000 do if v % 2 == 0 then v = v / 2 else v = 3 * v + 1 end s[#s + 1] = v end return s end
    local function paint(bb, x, y, w, h)
        local s = seq(n)
        local mx = 0
        for _, v in ipairs(s) do mx = math.max(mx, v) end
        local cx, cy, cw, ch = x + 70, y + 20, w - 100, math.floor(h * 0.5)
        K.box(bb, cx, cy, cw, ch, K.WHITE, K.GRAY, 2)
        local function px(i) return cx + (i - 1) / math.max(1, #s - 1) * cw end
        local function py(v) return cy + ch - math.log(v) / math.log(mx) * (ch - 10) end
        for i = 2, #s do K.line(bb, px(i - 1), py(s[i - 1]), px(i), py(s[i]), 3, s[i] > s[i - 1] and K.C.red or K.C.blue) end
        K.drawTextL(bb, K.fmt(mx, 0), 18, x + 4, cy, K.DARK)
        K.drawTextL(bb, "1", 18, x + 40, cy + ch - 24, K.DARK)
        K.drawText(bb, string.format("%d reaches 1 in %d steps, peaking at %s", n, #s - 1, K.fmt(mx, 0)), 28, x, cy + ch + 10, w, 40, K.C.navy, true)
        K.drawText(bb, "red = odd (×3+1), blue = even (÷2); height on a log scale", 20, x, cy + ch + 50, w, 30, K.DARK)
        -- stopping times for 1..N
        local N = 120
        local by, bh = cy + ch + 100, h - (ch + 140)
        local times, tmax = {}, 1
        for k = 1, N do times[k] = #seq(k) - 1; tmax = math.max(tmax, times[k]) end
        local bw = cw / N
        for k = 1, N do
            local hh = math.floor((bh - 30) * times[k] / tmax)
            K.fill(bb, cx + (k - 1) * bw, by + bh - 30 - hh, math.max(1, bw - 1), hh, k == n and K.C.orange or K.C.lblue)
        end
        K.drawTextL(bb, "steps for 1–" .. N .. " (orange = yours)", 18, cx, by + bh - 26, K.DARK)
    end
    local function set(v) if v and v >= 1 and v < 1e9 then n = math.floor(v); st:saveSetting("n", n); st:flush(); G.redraw(true) end end
    G = K.game{ title = "Collatz Explorer", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Number…", callback = function() K.input("Starting number", "", function(t) set(typed(t, "Starting number", true)) end, tostring(n), true) end },
          { text = "−1", callback = function() set(n - 1) end }, { text = "+1", callback = function() set(n + 1) end },
          { text = "Famous: 27", callback = function() set(27) end } } } }
    G.set("If n is even halve it, if odd make it 3n+1 — does it always reach 1?"); G.show()
end
