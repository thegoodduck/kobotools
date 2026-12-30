-- Monster Maker: Cute random monsters: blobby bodies, lots of eyes, horns, spots and silly names — tap for another
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("monstermaker")
    local seed = st:readSetting("seed") or os.time()
    local G
    -- start state from the seed: an exact LCG step (1103515245 split in 16-bit halves), then low half x high
    -- half, so seeds next to each other (Next, months) do not give pictures that step through the same pattern
    local function mixSeed(x)
        local function lcg(v) return ((v * 16838 % 32768) * 65536 + v * 20077 + 12345) % 2147483648 end
        x = lcg(math.floor(x) % 2147483648)
        x = (x + (x % 65536) * math.floor(x / 65536) + 1) % 2147483648
        return lcg(lcg(x))
    end
    local SYL = { "glo", "bub", "zor", "fli", "mog", "snu", "wib", "kra", "plo", "nib", "yum", "gax" }
    local function paint(bb, x, y, w, h)
        local state = mixSeed(seed)
        -- exact LCG: 1103515245 split in 16-bit halves (a plain multiply passes 2^53 and loses bits)
        local function rnd() state = ((state * 16838 % 32768) * 65536 + state * 20077 + 12345) % 2147483648; return state / 2147483648 end
        local function pick(t) return t[math.floor(rnd() * #t) + 1] end
        local bg = pick({ K.C.lyellow, K.C.lblue, K.C.lpink, K.C.lgreen, K.C.lpurple })
        K.fill(bb, x, y, w, h, bg)
        local col, spot = pick(K.SEQ), pick(K.SEQ)
        local cx, cy = x + w / 2, y + h * 0.5
        local R = math.min(w, h) * (0.24 + rnd() * 0.08)
        local stretch = 0.8 + rnd() * 0.5
        -- feet
        local nf = math.floor(rnd() * 3) + 2
        for k = 1, nf do local fx = cx + (k - (nf + 1) / 2) * R * 0.5; K.rrect(bb, fx - 24, cy + R * stretch * 0.75, 48, R * 0.45, col, 20) end
        -- horns
        if rnd() < 0.7 then for s = -1, 1, 2 do K.poly(bb, { cx + s * R * 0.35, cy - R * stretch * 0.75, cx + s * R * 0.75, cy - R * stretch * 1.3, cx + s * R * 0.65, cy - R * stretch * 0.6 }, K.rgb(0xF4, 0xEC, 0xD0)) end end
        -- body (stacked circles for a blobby shape)
        for k = -2, 2 do K.circle(bb, cx + k * R * 0.18, cy + (k % 2) * R * 0.05, R * (1 - math.abs(k) * 0.12), col) end
        K.circle(bb, cx, cy - R * (stretch - 1) * 0.6, R, col)
        -- spots
        for _ = 1, math.floor(rnd() * 8) do K.circle(bb, cx + (rnd() - 0.5) * R * 1.4, cy + (rnd() - 0.2) * R * 0.9, 10 + rnd() * 16, spot) end
        -- arms
        for s = -1, 1, 2 do K.line(bb, cx + s * R * 0.9, cy, cx + s * R * 1.4, cy - R * (rnd() * 0.6), 18, col) end
        -- eyes
        local ne = pick({ 1, 2, 2, 3, 4, 5 })
        for k = 1, ne do
            local ex = cx + (k - (ne + 1) / 2) * R * (ne > 3 and 0.32 or 0.42)
            local ey = cy - R * 0.35 + ((k % 2 == 0) and -R * 0.1 or 0)
            local er = R * (ne == 1 and 0.32 or 0.16)
            K.circle(bb, ex, ey, er, K.WHITE); K.circle(bb, ex + er * 0.2, ey + er * 0.1, er * 0.5, K.BLACK); K.circle(bb, ex + er * 0.35, ey - er * 0.15, er * 0.15, K.WHITE)
        end
        -- mouth with teeth
        local mw = R * (0.4 + rnd() * 0.4)
        K.rrect(bb, cx - mw / 2, cy + R * 0.25, mw, R * 0.22, K.rgb(0x60, 0x10, 0x20), 20)
        for k = 0, math.floor(mw / 24) - 1 do K.poly(bb, { cx - mw / 2 + 8 + k * 24, cy + R * 0.25, cx - mw / 2 + 20 + k * 24, cy + R * 0.25, cx - mw / 2 + 14 + k * 24, cy + R * 0.36 }, K.WHITE) end
        local name = (pick(SYL) .. pick(SYL) .. pick(SYL)):gsub("^%l", string.upper)
        K.drawText(bb, name .. " the " .. pick({ "Grumbly", "Ticklish", "Sleepy", "Hungry", "Shy", "Giggly", "Fluffy", "Sneaky" }), 38, x, y + h - 70, w, 56, K.BLACK, true)
    end
    G = K.game{ title = "Monster Maker", color = K.C.green, paint = paint, on_close = on_close, tap = function() seed = seed + 1; st:saveSetting("seed", seed); st:flush(); G.redraw(true) end, rows = {
        { { text = "New monster", callback = function() seed = os.time() + math.random(1, 9999); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end },
          { text = "Next ▶", callback = function() seed = seed + 1; st:saveSetting("seed", seed); st:flush(); G.redraw(true) end } } } }
    G.set("Tap for another monster"); G.show()
end
