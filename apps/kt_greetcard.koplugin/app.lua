-- Greeting Cards: Make a colourful card for birthdays, thanks, holidays or love: borders, motifs and your message
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("greetcard")
    local s = st:readSetting("s") or { occ = 1, msg = "Happy Birthday!", to = "Sam", from = "Love, Alex", seed = 1 }
    local OCC = { { "Birthday", "balloons", K.C.pink }, { "Thank you", "flowers", K.C.green }, { "Holidays", "snow", K.C.red }, { "Love", "hearts", K.C.red }, { "Congratulations", "stars", K.C.purple }, { "Get well", "suns", K.C.orange } }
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
    local function heart(bb, cx, cy, r, c) K.circle(bb, cx - r * 0.5, cy, r * 0.55, c); K.circle(bb, cx + r * 0.5, cy, r * 0.55, c); K.poly(bb, { cx - r * 1.02, cy + r * 0.15, cx + r * 1.02, cy + r * 0.15, cx, cy + r * 1.2 }, c) end
    local function star(bb, cx, cy, r, c) local p = {} for k = 0, 9 do local a = -math.pi / 2 + k * math.pi / 5; local rr = k % 2 == 0 and r or r * 0.42; p[#p + 1] = cx + rr * math.cos(a); p[#p + 1] = cy + rr * math.sin(a) end K.poly(bb, p, c) end
    local function motif(bb, kind, cx, cy, r, c)
        if kind == "balloons" then K.circle(bb, cx, cy, r, c); K.line(bb, cx, cy + r, cx + r * 0.2, cy + r * 2.4, 2, K.DARK)
        elseif kind == "flowers" then for k = 0, 4 do local a = k * 2 * math.pi / 5; K.circle(bb, cx + math.cos(a) * r * 0.6, cy + math.sin(a) * r * 0.6, r * 0.5, c) end K.circle(bb, cx, cy, r * 0.4, K.C.yellow)
        elseif kind == "snow" then for k = 0, 5 do local a = k * math.pi / 3; K.line(bb, cx, cy, cx + math.cos(a) * r, cy + math.sin(a) * r, 4, c) end
        elseif kind == "hearts" then heart(bb, cx, cy, r, c)
        elseif kind == "stars" then star(bb, cx, cy, r, c)
        else K.circle(bb, cx, cy, r * 0.6, c); for k = 0, 7 do local a = k * math.pi / 4; K.line(bb, cx + math.cos(a) * r * 0.75, cy + math.sin(a) * r * 0.75, cx + math.cos(a) * r * 1.1, cy + math.sin(a) * r * 1.1, 4, c) end end
    end
    local function paint(bb, x, y, w, h)
        local o = OCC[s.occ]
        local state = mixSeed(s.seed)
        -- exact LCG: 1103515245 split in 16-bit halves (a plain multiply passes 2^53 and loses bits)
        local function rnd() state = ((state * 16838 % 32768) * 65536 + state * 20077 + 12345) % 2147483648; return state / 2147483648 end
        K.fill(bb, x, y, w, h, K.rgb(0xFF, 0xFB, 0xF2))
        -- border of motifs
        local m = 70
        for k = 0, 11 do
            local cols = { o[3], K.C.blue, K.C.yellow, K.C.green, K.C.purple, K.C.orange }
            local c = cols[k % #cols + 1]
            motif(bb, o[2], x + m / 2 + k * (w - m) / 11, y + m / 2, 26, c)
            motif(bb, o[2], x + m / 2 + k * (w - m) / 11, y + h - m * 1.5, 26, cols[(k + 3) % #cols + 1])
        end
        for k = 1, 10 do
            local c = ({ o[3], K.C.blue, K.C.yellow, K.C.green })[k % 4 + 1]
            motif(bb, o[2], x + m / 2, y + m / 2 + k * (h - 2 * m) / 11, 22, c)
            motif(bb, o[2], x + w - m / 2, y + m / 2 + k * (h - 2 * m) / 11, 22, c)
        end
        -- scattered large motifs
        for _ = 1, 5 do motif(bb, o[2], x + 150 + rnd() * (w - 300), y + 180 + rnd() * (h * 0.25), 30 + rnd() * 30, K.SEQ[math.floor(rnd() * 8) + 1]) end
        K.drawText(bb, "Dear " .. s.to .. ",", 36, x, y + h * 0.42, w, 50, K.DARK)
        K.drawWrapped(bb, s.msg, 64, x + 120, y + h * 0.5, w - 240, o[3], true)
        K.drawText(bb, s.from, 34, x, y + h - 220, w, 50, K.DARK)
    end
    G = K.game{ title = "Greeting Cards", color = K.C.pink, paint = paint, on_close = on_close, rows = {
        { { text = "Occasion…", callback = function() local o = {} for i, v in ipairs(OCC) do o[i] = v[1] end K.choose("Occasion", o, function(i)
              local defaults = { "Happy Birthday!", "Thank you so much!", "Happy Holidays!", "I love you!", "Congratulations!", "Get well soon!" }
              s.occ = i; s.msg = defaults[i]; save(); G.redraw(true) end) end },
          { text = "Words…", callback = function() K.form("Card text", { { "To", s.to }, { "Message", s.msg }, { "From", s.from } }, function(v) s.to, s.msg, s.from = v[1], v[2], v[3]; save(); G.redraw(true) end) end },
          { text = "Shuffle", callback = function() s.seed = math.random(1, 1e6); save(); G.redraw(true) end } } } }
    G.set(OCC[s.occ][1] .. " card"); G.show()
end
