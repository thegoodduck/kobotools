-- Weaving Loom: Design 4-shaft weaving drafts: twill, goose-eye, herringbone; see the cloth woven in colour
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("loom")
    local WD, HT = 32, 36
    local s = st:readSetting("s")
    local PALS = {
        { "Indigo & cream", { { 30, 50, 120 } }, { { 240, 230, 200 } } },
        { "Tartan", { { 180, 30, 40 }, { 180, 30, 40 }, { 20, 60, 40 }, { 240, 200, 40 } }, { { 180, 30, 40 }, { 20, 60, 40 }, { 20, 60, 40 }, { 30, 40, 90 } } },
        { "Sunset", { { 230, 90, 30 }, { 230, 160, 40 } }, { { 120, 30, 90 } } },
        { "Sea", { { 20, 110, 160 }, { 40, 170, 170 } }, { { 240, 240, 230 }, { 20, 60, 110 } } },
        { "Rainbow", { { 220, 40, 40 }, { 240, 140, 30 }, { 240, 210, 40 }, { 40, 160, 60 }, { 40, 90, 200 }, { 130, 50, 180 } }, { { 30, 30, 30 } } },
    }
    local PRESETS = { "Twill", "Goose-eye diamonds", "Herringbone", "Plain weave", "Basket weave", "Broken twill" }
    local function tieTwill() return { { true, true, false, false }, { false, true, true, false }, { false, false, true, true }, { true, false, false, true } } end
    local function preset(i)
        local th, tr, tie = {}, {}, tieTwill()
        local point = { 1, 2, 3, 4, 3, 2 }
        for j = 1, WD do
            if i == 2 then th[j] = point[(j - 1) % 6 + 1]
            elseif i == 6 then th[j] = ({ 1, 2, 4, 3 })[(j - 1) % 4 + 1]
            elseif i == 5 then th[j] = ({ 1, 1, 2, 2 })[(j - 1) % 4 + 1]
            else th[j] = (j - 1) % 4 + 1 end
        end
        for k = 1, HT do
            if i == 2 then tr[k] = point[(k - 1) % 6 + 1]
            elseif i == 3 then local p = (k - 1) % 8; tr[k] = p < 4 and p + 1 or 8 - p
            elseif i == 4 or i == 5 then tr[k] = ({ 1, 2 })[(k - 1) % 2 + 1]
            else tr[k] = (k - 1) % 4 + 1 end
        end
        if i == 4 or i == 5 then tie = { { true, false, true, false }, { false, true, false, true }, { true, false, true, false }, { false, true, false, true } } end
        if i == 5 then tie = { { true, false, false, false }, { false, true, false, false }, { true, false, false, false }, { false, true, false, false } } end
        return { th = th, tr = tr, tie = tie, pal = s and s.pal or 1, preset = i }
    end
    -- a damaged draft is repaired in place: every readable thread, treadle and tie-up square is kept,
    -- damaged ones take the twill's value
    if type(s) == "table" then
        local d = preset(1)
        local function sh(v) return type(v) == "number" and v % 1 == 0 and v >= 1 and v <= 4 end
        for _, f in ipairs{ "th", "tr", "tie" } do if type(s[f]) ~= "table" then s[f] = d[f] end end
        for j = 1, WD do if not sh(s.th[j]) then s.th[j] = d.th[j] end end
        for k = 1, HT do if not sh(s.tr[k]) then s.tr[k] = d.tr[k] end end
        for t = 1, 4 do
            if type(s.tie[t]) ~= "table" then s.tie[t] = d.tie[t] end
            for q = 1, 4 do if type(s.tie[t][q]) ~= "boolean" then s.tie[t][q] = d.tie[t][q] end end
        end
        if not PALS[s.pal] then s.pal = 1 end
        if not PRESETS[s.preset] then s.preset = nil end
    else s = nil end
    s = s or preset(1)
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function geom(w, h)
        local cell = math.floor(math.min((w - 40) / (WD + 5), (h - 20) / (HT + 5)))
        local ox = math.floor((w - cell * (WD + 5)) / 2)
        return cell, ox, 10
    end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        ox, oy = x + ox, y + oy
        local P = PALS[s.pal]
        local cache = {}
        local function col(c) local k = c[1] * 65536 + c[2] * 256 + c[3]; cache[k] = cache[k] or K.rgb(c[1], c[2], c[3]); return cache[k] end
        -- threading grid (top): 4 rows
        for j = 1, WD do for sh = 1, 4 do
            local cx, cy = ox + (j - 1) * cell, oy + (4 - sh) * cell
            K.box(bb, cx, cy, cell, cell, s.th[j] == sh and K.BLACK or K.WHITE, K.LIGHT, 1)
        end end
        -- tie-up (top right)
        for t = 1, 4 do for sh = 1, 4 do
            local cx, cy = ox + (WD + 1 + t - 1) * cell, oy + (4 - sh) * cell
            K.box(bb, cx, cy, cell, cell, s.tie[t][sh] and K.C.red or K.WHITE, K.LIGHT, 1)
        end end
        -- treadling (right)
        local dy = oy + 5 * cell
        for k = 1, HT do for t = 1, 4 do
            local cx, cy = ox + (WD + 1 + t - 1) * cell, dy + (k - 1) * cell
            K.box(bb, cx, cy, cell, cell, s.tr[k] == t and K.BLACK or K.WHITE, K.LIGHT, 1)
        end end
        -- drawdown (the cloth)
        for k = 1, HT do
            local wc = col(P[3][(k - 1) % #P[3] + 1])
            for j = 1, WD do
                local up = s.tie[s.tr[k]][s.th[j]]
                local c = up and col(P[2][(j - 1) % #P[2] + 1]) or wc
                local cx, cy = ox + (j - 1) * cell, dy + (k - 1) * cell
                K.fill(bb, cx, cy, cell, cell, c)
                -- a little thread shading
                if up then K.fill(bb, cx + cell - 2, cy, 2, cell, K.rgb(0, 0, 0)) else K.fill(bb, cx, cy + cell - 2, cell, 2, K.rgb(0, 0, 0)) end
            end
        end
        K.border(bb, ox - 2, dy - 2, WD * cell + 4, HT * cell + 4, 2, K.BLACK)
    end
    local function tap(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        local j = math.floor((tx - ox) / cell) + 1
        local row = math.floor((ty - oy) / cell)
        if row >= 0 and row < 4 then
            local sh = 4 - row
            if j >= 1 and j <= WD then s.th[j] = sh
            elseif j >= WD + 2 and j <= WD + 5 then local t = j - WD - 1; s.tie[t][sh] = not s.tie[t][sh] end
        elseif row >= 5 and row < 5 + HT and j >= WD + 2 and j <= WD + 5 then
            s.tr[row - 4] = j - WD - 1
        else return end
        save(); G.redraw()
    end
    G = K.game{ title = "Weaving Loom", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Pattern…", callback = function() K.choose("Weaving pattern", PRESETS, function(i) local pal = s.pal; s = preset(i); s.pal = pal; save(); G.set(PRESETS[i]); G.redraw(true) end) end },
          { text = "Colours…", callback = function() local o = {} for i, p in ipairs(PALS) do o[i] = p[1] end K.choose("Yarn colours", o, function(i) s.pal = i; save(); G.redraw(true) end) end },
          { text = "Help", callback = function() K.viewer("Weaving Loom", "A weaving draft has four parts:\n\n• Threading (top): which of the 4 shafts each warp thread passes through. Tap to change.\n• Tie-up (top right, red): which shafts each treadle lifts. Tap to toggle.\n• Treadling (right): which treadle is pressed for each row of weft. Tap to change.\n• Drawdown (big area): the woven cloth. Where a shaft is lifted the warp colour shows; otherwise the weft colour.\n\nTry the presets, then edit them to invent your own cloth.") end } } } }
    G.set(PRESETS[s.preset or 1] .. " · tap the grids to edit"); G.show()
end
