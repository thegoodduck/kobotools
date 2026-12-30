-- Poster Maker: Bold motivational or event posters: your headline over generated colour backgrounds and shapes
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("postermaker")
    local s = st:readSetting("s") or { title = "DREAM BIG", sub = "start small, start today", style = 1, seed = 1 }
    local STY = { "Sunburst", "Gradient + circles", "Stripes", "Mountains", "Confetti" }
    local G
    -- start state from the seed: an exact LCG step (1103515245 split in 16-bit halves), then low half x high
    -- half, so seeds next to each other (Next, months) do not give pictures that step through the same pattern
    local function mixSeed(x)
        local function lcg(v) return ((v * 16838 % 32768) * 65536 + v * 20077 + 12345) % 2147483648 end
        x = lcg(math.floor(x) % 2147483648)
        x = (x + (x % 65536) * math.floor(x / 65536) + 1) % 2147483648
        return lcg(lcg(x))
    end
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local state = mixSeed(s.seed)
        -- exact LCG: 1103515245 split in 16-bit halves (a plain multiply passes 2^53 and loses bits)
        local function rnd() state = ((state * 16838 % 32768) * 65536 + state * 20077 + 12345) % 2147483648; return state / 2147483648 end
        local P = ({ { K.C.orange, K.C.yellow, K.C.red }, { K.C.navy, K.C.purple, K.C.pink }, { K.C.teal, K.C.lime, K.C.blue }, { K.C.red, K.C.navy, K.C.yellow } })[math.floor(rnd() * 4) + 1]
        if s.style == 1 then
            K.fill(bb, x, y, w, h, P[1])
            local cx, cy = x + w / 2, y + h * 0.55
            for k = 0, 23, 2 do local a0, a1 = k * math.pi / 12, (k + 1) * math.pi / 12; local function cl(px, py) return K.clamp(px, x, x + w), K.clamp(py, y, y + h) end; local ax, ay = cl(cx + math.cos(a0) * h, cy + math.sin(a0) * h); local bx, by = cl(cx + math.cos(a1) * h, cy + math.sin(a1) * h); K.poly(bb, { cx, cy, ax, ay, bx, by }, P[2]) end
        elseif s.style == 2 then
            for py = 0, h - 1, 8 do local t = py / h; K.fill(bb, x, y + py, w, 8, t < 0.5 and P[1] or P[2]) end
            for _ = 1, 9 do local r = 40 + rnd() * 120; K.circle(bb, x + r + rnd() * (w - 2 * r), y + r + rnd() * (h - 2 * r), r, P[3]) end
        elseif s.style == 3 then
            for k = 0, 20 do K.fill(bb, x, y + k * h / 20, w, h / 20 + 1, k % 2 == 0 and P[1] or P[2]) end
        elseif s.style == 4 then
            K.fill(bb, x, y, w, h, P[2])
            K.circle(bb, x + w * 0.7, y + h * 0.35, 90, K.C.yellow)
            for L = 1, 3 do local base = y + h * (0.55 + L * 0.1); local col = P[(L % 3) + 1]; for px = 0, w, 6 do local hy = base - 80 * math.sin(px / w * 3 + L) - 40; K.fill(bb, x + px, hy, 6, y + h - hy, col) end end
        else
            K.fill(bb, x, y, w, h, K.WHITE)
            for _ = 1, 160 do K.rrect(bb, x + rnd() * (w - 40), y + rnd() * (h - 20), 14 + rnd() * 20, 8 + rnd() * 10, K.SEQ[math.floor(rnd() * #K.SEQ) + 1], 3) end
        end
        -- trim anything outside the board
        -- headline band
        local bh = 300
        K.rrect(bb, x + 30, y + h / 2 - bh / 2 - 60, w - 60, bh, K.rgb(0x10, 0x10, 0x18), 26)
        K.drawWrapped(bb, s.title, 86, x + 70, y + h / 2 - bh / 2 - 30, w - 140, K.WHITE, true)
        K.drawText(bb, s.sub, 32, x + 30, y + h / 2 + bh / 2 - 20, w - 60, 60, s.style == 5 and K.BLACK or K.WHITE, true)
    end
    G = K.game{ title = "Poster Maker", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Words…", callback = function() K.form("Poster text", { { "Headline", s.title }, { "Subtitle", s.sub } }, function(v) s.title = v[1]:upper(); s.sub = v[2]; save(); G.redraw(true) end) end },
          { text = "Style ▶", callback = function() s.style = s.style % #STY + 1; save(); G.set(STY[s.style]); G.redraw(true) end },
          { text = "Shuffle", callback = function() s.seed = math.random(1, 1e6); save(); G.redraw(true) end } } } }
    G.set(STY[s.style]); G.show()
end
