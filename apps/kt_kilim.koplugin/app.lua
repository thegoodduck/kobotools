-- Kilim Rugs: Generative woven-rug patterns: mirrored diamond and hook motifs in rich, warm colours
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("kilim")
    local seed = st:readSetting("seed") or os.time()
    local pal = st:readSetting("pal", 1)
    local PALS = {
        { "Anatolian", { { 160, 30, 30 }, { 30, 40, 90 }, { 230, 190, 110 }, { 240, 230, 210 }, { 40, 90, 60 } } },
        { "Desert", { { 190, 90, 40 }, { 230, 170, 90 }, { 110, 60, 40 }, { 245, 230, 200 }, { 60, 90, 110 } } },
        { "Indigo", { { 30, 50, 110 }, { 90, 130, 190 }, { 230, 225, 210 }, { 170, 40, 50 }, { 20, 20, 30 } } },
        { "Berry", { { 120, 30, 80 }, { 220, 90, 120 }, { 250, 220, 200 }, { 50, 30, 60 }, { 230, 160, 60 } } },
    }
    local G
    -- start state from the seed: an exact LCG step (1103515245 split in 16-bit halves), then low half x high
    -- half, so seeds next to each other (Next, months) do not give pictures that step through the same pattern
    local function mixSeed(x)
        local function lcg(v) return ((v * 16838 % 32768) * 65536 + v * 20077 + 12345) % 2147483648 end
        x = lcg(math.floor(x) % 2147483648)
        x = (x + (x % 65536) * math.floor(x / 65536) + 1) % 2147483648
        return lcg(lcg(x))
    end
    local function paint(bb, x, y, w, h)
        local state = mixSeed(seed)
        -- exact LCG: 1103515245 split in 16-bit halves (a plain multiply passes 2^53 and loses bits)
        local function rnd(n) state = ((state * 16838 % 32768) * 65536 + state * 20077 + 12345) % 2147483648; return math.floor(state / 2147483648 * n) + 1 end
        local P = PALS[pal][2]
        local cache = {}
        local function C(i) if not cache[i] then local c = P[(i - 1) % #P + 1]; cache[i] = K.rgb(c[1], c[2], c[3]) end return cache[i] end
        local cell = 12
        local cols, rows = math.floor((w - 40) / cell), math.floor((h - 40) / cell)
        local ox, oy = x + math.floor((w - cols * cell) / 2), y + math.floor((h - rows * cell) / 2)
        -- motif: a quarter pattern mirrored in both directions
        local mw, mh = rnd(6) + 9, rnd(6) + 9
        local motif = {}
        for r = 0, mh - 1 do motif[r] = {} for c = 0, mw - 1 do
            local d = math.abs(r) + math.abs(c)
            local ring = (d + rnd(2)) % 5
            motif[r][c] = (d % 3 == 0 and r > 1) and 1 or (ring % 2 == 0 and 2 + (ring % 3) or 4)
        end end
        local band = rnd(4) + 2
        for r = 0, rows - 1 do for c = 0, cols - 1 do
            local col
            if r < band or r >= rows - band or c < band or c >= cols - band then
                col = ((r + c) % 4 < 2) and 1 or 2
            else
                local rr, cc = (r - band) % (2 * mh), (c - band) % (2 * mw)
                if rr >= mh then rr = 2 * mh - 1 - rr end
                if cc >= mw then cc = 2 * mw - 1 - cc end
                col = motif[rr][cc]
            end
            K.fill(bb, ox + c * cell, oy + r * cell, cell, cell, C(col))
        end end
        -- fringe
        for c = 0, cols - 1, 2 do K.fill(bb, ox + c * cell + 4, oy - 18, 3, 18, C(4)); K.fill(bb, ox + c * cell + 4, oy + rows * cell, 3, 18, C(4)) end
    end
    G = K.game{ title = "Kilim Rugs", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Weave new", callback = function() seed = os.time() + math.random(1, 99999); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end },
          { text = "Palette…", callback = function() local o = {} for i, p in ipairs(PALS) do o[i] = p[1] end K.choose("Palette", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.set(PALS[i][1]); G.redraw(true) end) end } } } }
    G.set(PALS[pal][1] .. " · mirrored like a flat-woven rug"); G.show()
end
