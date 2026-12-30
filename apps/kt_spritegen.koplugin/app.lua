-- Sprite Generator: Endless symmetric pixel-art creatures and spaceships, generated in colourful sheets
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("spritegen")
    local seed = st:readSetting("seed") or os.time()
    local kind = st:readSetting("kind", 1)
    local KINDS = { "Critters", "Spaceships", "Robots" }
    local G
    -- start state from the seed: an exact LCG step (1103515245 split in 16-bit halves), then low half x high
    -- half, so seeds next to each other (Next, months) do not give pictures that step through the same pattern
    local function mixSeed(x)
        local function lcg(v) return ((v * 16838 % 32768) * 65536 + v * 20077 + 12345) % 2147483648 end
        x = lcg(math.floor(x) % 2147483648)
        x = (x + (x % 65536) * math.floor(x / 65536) + 1) % 2147483648
        return lcg(lcg(x))
    end
    local function sprite(rnd)
        local W, H = 8, 8
        local half = {}
        for r = 1, H do half[r] = {} for c = 1, W / 2 do
            local p = rnd()
            if kind == 2 then p = p * (1.3 - math.abs(r - 5) * 0.15) * (c >= 3 and 1.3 or 0.7) end
            if kind == 3 then p = (c >= 2 and r >= 2 and r <= 7) and p * 1.4 or p * 0.3 end
            half[r][c] = p > 0.5 and (rnd() < 0.25 and 2 or 1) or 0
        end end
        local g = {}
        for r = 1, H do g[r] = {} for c = 1, W / 2 do g[r][c] = half[r][c]; g[r][W + 1 - c] = half[r][c] end end
        return g
    end
    local function paint(bb, x, y, w, h)
        local cols, rows = 4, 5
        local cw, ch = math.floor(w / cols), math.floor(h / rows)
        local n = 0
        local state = mixSeed(seed)
        -- exact LCG: 1103515245 split in 16-bit halves (a plain multiply passes 2^53 and loses bits)
        local function rnd() state = ((state * 16838 % 32768) * 65536 + state * 20077 + 12345) % 2147483648; return state / 2147483648 end
        for r = 0, rows - 1 do for c = 0, cols - 1 do
            n = n + 1
            local g = sprite(rnd)
            local hue = K.SEQ[math.floor(rnd() * #K.SEQ) + 1]
            local acc = K.SEQ[math.floor(rnd() * #K.SEQ) + 1]
            local px = math.floor(math.min(cw, ch) * 0.8 / 8)
            local ox, oy = x + c * cw + math.floor((cw - px * 8) / 2), y + r * ch + math.floor((ch - px * 8) / 2)
            K.rrect(bb, x + c * cw + 6, y + r * ch + 6, cw - 12, ch - 12, K.rgb(0xF2, 0xF2, 0xF8), 12)
            for rr = 1, 8 do for cc = 1, 8 do
                local v = g[rr][cc]
                if v > 0 then K.fill(bb, ox + (cc - 1) * px, oy + (rr - 1) * px, px, px, v == 2 and acc or hue) end
            end end
            -- eyes for critters
            if kind == 1 then K.fill(bb, ox + 2 * px, oy + 2 * px, px, px, K.WHITE); K.fill(bb, ox + 5 * px, oy + 2 * px, px, px, K.WHITE) end
        end end
    end
    G = K.game{ title = "Sprite Generator", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "New sheet", callback = function() seed = os.time() + math.random(1, 99999); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end },
          { text = "Kind…", callback = function() K.choose("Kind", KINDS, function(i) kind = i; st:saveSetting("kind", i); st:flush(); G.set(KINDS[i]); G.redraw(true) end) end } } } }
    G.set(KINDS[kind] .. " · 20 sprites per sheet"); G.show()
end
