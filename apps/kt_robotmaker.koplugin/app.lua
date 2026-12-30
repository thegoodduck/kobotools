-- Robot Maker: Generate friendly robots from random parts — heads, antennas, eyes, arms and badges — in bright colours
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("robotmaker")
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
    local NAMES1 = { "Bolt", "Cog", "Zippy", "Sprocket", "Beep", "Gizmo", "Rusty", "Pixel", "Widget", "Chip", "Servo", "Dynamo" }
    local function paint(bb, x, y, w, h)
        local state = mixSeed(seed)
        -- exact LCG: 1103515245 split in 16-bit halves (a plain multiply passes 2^53 and loses bits)
        local function rnd() state = ((state * 16838 % 32768) * 65536 + state * 20077 + 12345) % 2147483648; return state / 2147483648 end
        local function pick(t) return t[math.floor(rnd() * #t) + 1] end
        K.fill(bb, x, y, w, h, K.rgb(0xEE, 0xF4, 0xFF))
        for k = 0, 10 do K.fill(bb, x, y + h * 0.82 + k * 4, w, 2, K.rgb(0xC8, 0xD4, 0xE8)) end
        local body, accent, eyeC = pick(K.SEQ), pick(K.SEQ), pick({ K.C.yellow, K.C.cyan, K.C.lime, K.C.pink, K.WHITE })
        local cx = x + w / 2
        local headW, headH = w * (0.3 + rnd() * 0.15), h * (0.14 + rnd() * 0.06)
        local bodyW, bodyH = w * (0.36 + rnd() * 0.14), h * (0.25 + rnd() * 0.08)
        local headY = y + h * 0.18
        local bodyY = headY + headH + 20
        -- legs or wheels
        if rnd() < 0.5 then
            for s = -1, 1, 2 do K.rrect(bb, cx + s * bodyW * 0.25 - 25, bodyY + bodyH, 50, h * 0.14, K.DARK, 12); K.rrect(bb, cx + s * bodyW * 0.25 - 40, bodyY + bodyH + h * 0.13, 80, 30, accent, 10) end
        else
            K.rrect(bb, cx - bodyW * 0.4, bodyY + bodyH, bodyW * 0.8, 30, K.DARK, 8)
            for s = -1, 1, 2 do K.circle(bb, cx + s * bodyW * 0.3, bodyY + bodyH + 60, 45, K.BLACK); K.circle(bb, cx + s * bodyW * 0.3, bodyY + bodyH + 60, 20, accent) end
        end
        -- arms
        for s = -1, 1, 2 do
            local ax = cx + s * (bodyW / 2 + 10)
            local hx, hy = ax + s * 60, bodyY + 40 + (rnd() < 0.5 and -80 or 90)
            K.line(bb, ax, bodyY + 40, hx, hy, 16, K.DARK)
            K.circle(bb, hx, hy, 22, accent)
        end
        K.rrect(bb, cx - bodyW / 2, bodyY, bodyW, bodyH, body, 24)
        -- chest panel
        K.rrect(bb, cx - bodyW * 0.3, bodyY + bodyH * 0.2, bodyW * 0.6, bodyH * 0.45, K.rgb(0x30, 0x30, 0x40), 14)
        for k = 1, 3 do K.circle(bb, cx - bodyW * 0.18 + (k - 1) * bodyW * 0.18, bodyY + bodyH * 0.32, 12, pick({ K.C.red, K.C.yellow, K.C.green, K.C.blue })) end
        for k = 1, 4 do K.fill(bb, cx - bodyW * 0.22, bodyY + bodyH * 0.45 + k * 10, bodyW * 0.44 * rnd() + 20, 5, K.C.lime) end
        -- neck and head
        K.fill(bb, cx - 20, headY + headH - 4, 40, 28, K.DARK)
        if rnd() < 0.5 then K.rrect(bb, cx - headW / 2, headY, headW, headH, body, 20) else K.circle(bb, cx, headY + headH / 2, headH * 0.7, body) end
        -- antenna
        local at = math.floor(rnd() * 3)
        if at == 0 then K.line(bb, cx, headY, cx, headY - 60, 6, K.DARK); K.circle(bb, cx, headY - 66, 14, K.C.red)
        elseif at == 1 then for s = -1, 1, 2 do K.line(bb, cx + s * 30, headY, cx + s * 60, headY - 50, 5, K.DARK); K.circle(bb, cx + s * 60, headY - 54, 10, accent) end
        else K.poly(bb, { cx - 30, headY, cx, headY - 40, cx + 30, headY }, accent) end
        -- eyes
        local ne = rnd() < 0.2 and 1 or (rnd() < 0.85 and 2 or 3)
        for k = 1, ne do
            local ex = cx + (k - (ne + 1) / 2) * headW * 0.3
            K.circle(bb, ex, headY + headH * 0.42, headH * 0.17, K.BLACK)
            K.circle(bb, ex, headY + headH * 0.42, headH * 0.11, eyeC)
        end
        -- mouth
        if rnd() < 0.5 then for k = -3, 3 do K.fill(bb, cx + k * 14 - 5, headY + headH * 0.72, 10, 10, K.WHITE) end
        else for k = -4, 4 do local t = k / 4; K.circle(bb, cx + t * headW * 0.22, headY + headH * 0.7 + (1 - t * t) * 10, 4, K.BLACK) end end
        local name = pick(NAMES1) .. "-" .. math.floor(rnd() * 900 + 100)
        K.drawText(bb, name, 40, x, y + h - 70, w, 56, K.C.navy, true)
    end
    G = K.game{ title = "Robot Maker", color = K.C.blue, paint = paint, on_close = on_close, tap = function() seed = seed + 1; st:saveSetting("seed", seed); st:flush(); G.redraw(true) end, rows = {
        { { text = "New robot", callback = function() seed = os.time() + math.random(1, 9999); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end },
          { text = "Next ▶", callback = function() seed = seed + 1; st:saveSetting("seed", seed); st:flush(); G.redraw(true) end } } } }
    G.set("Tap for another robot"); G.show()
end
