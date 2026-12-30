-- Art Calendar: A wall-calendar page for any month: generated artwork on top, colour-coded weekends and today
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("artcalendar")
    local month = K.dayNum(K.today())
    local seed = st:readSetting("seed", 7)
    local G
    -- start state from the seed: an exact LCG step (1103515245 split in 16-bit halves), then low half x high
    -- half, so seeds next to each other (Next, months) do not give pictures that step through the same pattern
    local function mixSeed(x)
        local function lcg(v) return ((v * 16838 % 32768) * 65536 + v * 20077 + 12345) % 2147483648 end
        x = lcg(math.floor(x) % 2147483648)
        x = (x + (x % 65536) * math.floor(x / 65536) + 1) % 2147483648
        return lcg(lcg(x))
    end
    local function ym(dn) local t = os.date("*t", dn * 86400 + 43200); return t.year, t.month end
    local function art(bb, x, y, w, h, m)
        local state = mixSeed(seed + m * 97)
        -- exact LCG: 1103515245 split in 16-bit halves (a plain multiply passes 2^53 and loses bits)
        local function rnd() state = ((state * 16838 % 32768) * 65536 + state * 20077 + 12345) % 2147483648; return state / 2147483648 end
        local seasons = { { 150, 190, 230 }, { 170, 200, 240 }, { 180, 230, 180 }, { 200, 240, 170 }, { 230, 240, 150 }, { 250, 220, 120 }, { 250, 200, 110 }, { 250, 180, 100 }, { 240, 160, 90 }, { 220, 120, 70 }, { 170, 140, 130 }, { 160, 180, 220 } }
        local c = seasons[m]
        for py = 0, h - 1, 6 do local t = py / h; K.fill(bb, x, y + py, w, 6, K.rgb(math.floor(c[1] * (1 - t * 0.3)), math.floor(c[2] * (1 - t * 0.3)), math.floor(c[3]))) end
        K.circle(bb, x + w * (0.2 + rnd() * 0.6), y + h * 0.3, 50, m >= 5 and m <= 8 and K.C.yellow or K.rgb(250, 245, 230))
        for L = 1, 3 do
            local col = K.rgb(math.floor(c[1] * 0.5 / L + 30), math.floor(c[2] * 0.6 / L + 40), math.floor(c[3] * 0.4 / L + 30))
            local base, amp, f, ph = y + h * (0.5 + L * 0.13), h * 0.12, 2 + rnd() * 4, rnd() * 6
            for px = 0, w, 6 do local hy = base - amp * math.sin(px / w * f + ph); K.fill(bb, x + px, hy, 6, y + h - hy, col) end
        end
        if m == 12 or m <= 2 then for _ = 1, 80 do K.circle(bb, x + rnd() * w, y + rnd() * h, 3, K.WHITE) end end
        if m >= 9 and m <= 11 then for _ = 1, 40 do K.circle(bb, x + rnd() * w, y + h * (0.6 + rnd() * 0.4), 6, ({ K.C.orange, K.C.red, K.C.yellow })[math.floor(rnd() * 3) + 1]) end end
        if m >= 3 and m <= 5 then for _ = 1, 40 do K.circle(bb, x + rnd() * w, y + h * (0.65 + rnd() * 0.35), 5, ({ K.C.pink, K.WHITE, K.C.yellow })[math.floor(rnd() * 3) + 1]) end end
    end
    local function paint(bb, x, y, w, h)
        local yr, mo = ym(month)
        local ah = math.floor(h * 0.42)
        art(bb, x, y, w, ah, mo)
        K.fill(bb, x, y + ah, w, h - ah, K.WHITE)
        local first = K.dayNum(string.format("%04d-%02d-01", yr, mo))
        local nextm = K.dayNum(string.format("%04d-%02d-01", mo == 12 and yr + 1 or yr, mo == 12 and 1 or mo + 1))
        local wd = (tonumber(os.date("%w", first * 86400 + 43200)) + 6) % 7
        K.drawText(bb, os.date("%B %Y", first * 86400 + 43200):upper(), 44, x, y + ah + 10, w, 60, K.BLACK, true)
        local cw = math.floor((w - 20) / 7)
        local ch = math.floor((h - ah - 120) / 6)
        for i, n in ipairs({ "MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN" }) do K.drawText(bb, n, 20, x + 10 + (i - 1) * cw, y + ah + 74, cw, 30, i >= 6 and K.C.red or K.DARK, true) end
        local today = K.dayNum(K.today())
        for dn = first, nextm - 1 do
            local idx = wd + dn - first
            local cx, cy = x + 10 + (idx % 7) * cw, y + ah + 108 + math.floor(idx / 7) * ch
            if dn == today then K.circle(bb, cx + cw / 2, cy + ch / 2, math.min(cw, ch) * 0.4, K.C.red) end
            K.drawText(bb, tostring(dn - first + 1), 30, cx, cy, cw, ch, dn == today and K.WHITE or (idx % 7 >= 5 and K.C.red or K.BLACK), dn == today)
        end
    end
    local function shift(n) local yr, mo = ym(month); mo = mo + n; if mo == 0 then mo, yr = 12, yr - 1 elseif mo == 13 then mo, yr = 1, yr + 1 end month = K.dayNum(string.format("%04d-%02d-15", yr, mo)); G.redraw(true) end
    G = K.game{ title = "Art Calendar", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "◀ Month", callback = function() shift(-1) end }, { text = "Today", callback = function() month = K.dayNum(K.today()); G.redraw(true) end }, { text = "Month ▶", callback = function() shift(1) end },
          { text = "New art", callback = function() seed = math.random(1, 1e6); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end } } } }
    G.set("Artwork changes with the seasons"); G.show()
end
