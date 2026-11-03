-- Stained Glass: Generative stained-glass windows: tap to add panes, pick a palette, lead lines in black
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.stainedglass = function(on_close)
    local K = require("ktkit")
    K.seed()
    local PAL = {
        { "Cathedral", { { 180, 20, 40 }, { 20, 60, 170 }, { 240, 190, 20 }, { 30, 130, 60 }, { 120, 40, 150 }, { 230, 110, 20 } } },
        { "Ocean", { { 10, 60, 140 }, { 20, 120, 190 }, { 60, 180, 210 }, { 140, 220, 230 }, { 20, 150, 130 }, { 240, 240, 220 } } },
        { "Autumn", { { 160, 40, 20 }, { 220, 100, 20 }, { 240, 180, 40 }, { 120, 80, 30 }, { 90, 120, 30 }, { 200, 60, 60 } } },
        { "Spring", { { 250, 160, 190 }, { 170, 220, 120 }, { 255, 230, 120 }, { 150, 200, 250 }, { 220, 170, 250 }, { 120, 200, 160 } } },
    }
    local st = K.settings("stainedglass")
    local pal = st:readSetting("pal", 1)
    local seeds, V, G
    local function build(w, h)
        local B = 4
        local cols, rows = math.ceil(w / B), math.ceil(h / B)
        local lab = {}
        for j = 0, rows - 1 do
            local py = j * B + B / 2
            local r = {}
            for i = 0, cols - 1 do
                local px = i * B + B / 2
                local best, bd = 1, 1e18
                for k = 1, #seeds do local s = seeds[k]; local dx, dy = s[1] - px, s[2] - py; local d = dx * dx + dy * dy; if d < bd then bd, best = d, k end end
                r[i] = best
            end
            lab[j] = r
        end
        V = { lab = lab, cols = cols, rows = rows, B = B, w = w, h = h }
    end
    local function newWindow(n)
        seeds = {}
        for _ = 1, n do seeds[#seeds + 1] = { math.random(0, G.bw), math.random(0, G.bh), math.random(1, 6), 0.75 + math.random() * 0.35 } end
        V = nil
    end
    local function colorOf(k)
        local s = seeds[k]
        local c = PAL[pal][2][s[3]]
        local f = s[4]
        return K.rgb(math.min(255, math.floor(c[1] * f)), math.min(255, math.floor(c[2] * f)), math.min(255, math.floor(c[3] * f)))
    end
    local function paint(bb, x, y, w, h)
        if not V then build(w, h) end
        local cache = {}
        for j = 0, V.rows - 1 do
            local r = V.lab[j]
            local i = 0
            while i < V.cols do
                local k = r[i]
                local i2 = i
                while i2 + 1 < V.cols and r[i2 + 1] == k do i2 = i2 + 1 end
                cache[k] = cache[k] or colorOf(k)
                K.fill(bb, x + i * V.B, y + j * V.B, math.min(w - i * V.B, (i2 - i + 1) * V.B), math.min(V.B, h - j * V.B), cache[k])
                i = i2 + 1
            end
        end
        local lead = K.rgb(0x20, 0x20, 0x20)
        for j = 0, V.rows - 1 do
            local r, r2 = V.lab[j], V.lab[j + 1]
            for i = 0, V.cols - 1 do
                local k = r[i]
                if (i + 1 < V.cols and r[i + 1] ~= k) or (r2 and r2[i] ~= k) then K.fill(bb, x + i * V.B, y + j * V.B, math.min(V.B + 2, w - i * V.B), math.min(V.B + 2, h - j * V.B), lead) end
            end
        end
        K.border(bb, x, y, w, h, 10, lead)
    end
    local function tap(tx, ty)
        seeds[#seeds + 1] = { tx, ty, math.random(1, 6), 0.75 + math.random() * 0.35 }
        V = nil; G.set(#seeds .. " panes · " .. PAL[pal][1]); G.redraw()
    end
    G = K.game{ title = "Stained Glass", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New (few)", callback = function() newWindow(25); G.set("25 panes · " .. PAL[pal][1]); G.redraw(true) end },
          { text = "New (many)", callback = function() newWindow(90); G.set("90 panes · " .. PAL[pal][1]); G.redraw(true) end },
          { text = "Palette…", callback = function() local o = {} for i, p in ipairs(PAL) do o[i] = p[1] end K.choose("Palette", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.set(#seeds .. " panes · " .. PAL[pal][1]); G.redraw(true) end) end },
          { text = "Recolour", callback = function() for _, s in ipairs(seeds) do s[3] = math.random(1, 6) end G.redraw(true) end } } } }
    newWindow(45)
    G.set("Tap anywhere to add a pane · " .. PAL[pal][1]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_stainedglass", is_doc_only = false }
