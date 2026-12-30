-- Book Cover Maker: Design a book cover from your title and author: generated layouts, shapes and colour schemes
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("bookcover")
    local s = st:readSetting("s") or { title = "The Quiet Lighthouse", author = "A. N. Author", seed = os.time(), style = 1 }
    local STYLES = { "Swiss modern", "Sunburst", "Waves", "Mid-century", "Minimal" }
    local SCH = { { K.C.navy, K.C.orange, K.rgb(0xF4, 0xEC, 0xD8) }, { K.C.red, K.C.yellow, K.BLACK }, { K.C.teal, K.C.lyellow, K.C.navy }, { K.C.purple, K.C.pink, K.WHITE }, { K.C.green, K.C.lbrown, K.C.brown } }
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
        local C = SCH[math.floor(rnd() * #SCH) + 1]
        local bw = math.floor(math.min(w - 80, (h - 40) * 0.66))
        local bh = math.floor(bw * 1.5)
        local bx, by = x + math.floor((w - bw) / 2), y + math.floor((h - bh) / 2)
        K.fill(bb, x, y, w, h, K.rgb(0xD8, 0xD8, 0xDE))
        K.fill(bb, bx + 14, by + 14, bw, bh, K.rgb(0x90, 0x90, 0x98))
        K.fill(bb, bx, by, bw, bh, C[1])
        -- the style's shapes are drawn through a stand-in for bb that cuts every rectangle (the kit's circles
        -- and polygons are rows of rectangles) to the cover, so nothing spills onto the page or the buttons
        local real = bb
        local function cut(px, py, pw, ph)
            local x0, y0 = math.max(math.floor(px), bx), math.max(math.floor(py), by)
            local x1, y1 = math.min(math.floor(px + pw), bx + bw), math.min(math.floor(py + ph), by + bh)
            if x1 > x0 and y1 > y0 then return x0, y0, x1 - x0, y1 - y0 end
        end
        bb = {
            paintRect = function(_, px, py, pw, ph, c)
                local a, b2, cw, ch = cut(px, py, pw, ph) if a then real:paintRect(a, b2, cw, ch, c) end
            end,
            paintRectRGB32 = function(_, px, py, pw, ph, c)
                local a, b2, cw, ch = cut(px, py, pw, ph) if a then real:paintRectRGB32(a, b2, cw, ch, c) end
            end,
        }
        local st2 = s.style
        if st2 == 1 then
            for _ = 1, 6 do
                local cx, cy, r = bx + rnd() * bw, by + bh * 0.15 + rnd() * bh * 0.5, 30 + rnd() * bw * 0.3
                if rnd() < 0.5 then K.circle(bb, cx, cy, r, C[2]) else K.fill(bb, cx - r / 2, cy - r / 2, r, r * (0.3 + rnd()), C[3]) end
            end
        elseif st2 == 2 then
            local cx, cy = bx + bw / 2, by + bh * 0.42
            for k = 0, 23 do local a0, a1 = k * math.pi / 12, (k + 0.5) * math.pi / 12; K.poly(bb, { cx, cy, cx + math.cos(a0) * bw * 0.62, cy + math.sin(a0) * bw * 0.62, cx + math.cos(a1) * bw * 0.62, cy + math.sin(a1) * bw * 0.62 }, C[2]) end
            K.circle(bb, cx, cy, bw * 0.16, C[3])
        elseif st2 == 3 then
            for k = 0, 9 do
                local yy = by + bh * 0.35 + k * bh * 0.05
                local col = k % 2 == 0 and C[2] or C[3]
                for px = 0, bw, 4 do K.fill(bb, bx + px, yy + math.sin(px / bw * 6.28 * 2 + k) * 14, 4, bh * 0.05 + 2, col) end
            end
        elseif st2 == 4 then
            for k = 0, 4 do
                local cx = bx + bw * (0.15 + rnd() * 0.7)
                K.poly(bb, { cx, by + bh * 0.2, cx + 60 + rnd() * 60, by + bh * 0.7, cx - 60 - rnd() * 60, by + bh * 0.7 }, k % 2 == 0 and C[2] or C[3])
            end
            K.circle(bb, bx + bw * 0.75, by + bh * 0.22, bw * 0.08, C[3])
        else
            K.fill(bb, bx + bw * 0.1, by + bh * 0.5, bw * 0.8, 6, C[2])
        end
        bb = real
        -- title block
        local tb = by + bh * 0.66
        K.fill(bb, bx, tb, bw, bh * 0.26, C[3])
        local tcol = K.lum(C[3]) > 150 and K.BLACK or K.WHITE
        K.drawWrapped(bb, s.title:upper(), math.floor(bw / 12), bx + 24, tb + 18, bw - 48, tcol, true)
        K.drawTextL(bb, s.author, math.floor(bw / 22), bx + 24, by + bh - bw / 22 - 30, tcol)
        K.fill(bb, bx, by, 10, bh, K.rgb(0, 0, 0))
    end
    G = K.game{ title = "Book Cover Maker", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Title & author…", callback = function() K.form("Your book", { { "Title", s.title }, { "Author", s.author } }, function(v) s.title = v[1] ~= "" and v[1] or s.title; s.author = v[2]; save(); G.redraw(true) end) end },
          { text = "Style…", callback = function() K.choose("Cover style", STYLES, function(i) s.style = i; save(); G.redraw(true) end) end },
          { text = "Shuffle", callback = function() s.seed = os.time() + math.random(1, 99999); save(); G.redraw(true) end } } } }
    G.set(STYLES[s.style]); G.show()
end
