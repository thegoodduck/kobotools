-- Circle Packing: Fill the page with touching circles in colour; tap to drop the largest circle that fits
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.circlepack = function(on_close)
    local K = require("ktkit")
    K.seed()
    local PAL = {
        { "Rainbow", K.SEQ }, { "Pastel", K.LSEQ },
        { "Ocean", { K.C.blue, K.C.teal, K.C.cyan, K.C.navy, K.C.lblue } },
        { "Fire", { K.C.red, K.C.orange, K.C.yellow, K.C.lorange, K.C.brown } },
    }
    local st = K.settings("circlepack")
    local pal = st:readSetting("pal", 1)
    local circles, G = {}, nil
    local function fits(cx, cy, w, h)
        local r = math.min(cx, cy, w - cx, h - cy)
        for _, c in ipairs(circles) do
            local d = math.sqrt((c[1] - cx) ^ 2 + (c[2] - cy) ^ 2) - c[3] - 3
            if d < r then r = d end
            if r <= 0 then return 0 end
        end
        return r
    end
    local function add(n, maxr)
        local w, h = G.bw, G.bh
        local tries = 0
        local added = 0
        while added < n and tries < n * 30 do
            tries = tries + 1
            local cx, cy = math.random(4, w - 4), math.random(4, h - 4)
            local r = math.min(maxr, fits(cx, cy, w, h))
            if r >= 6 then circles[#circles + 1] = { cx, cy, r, math.random(#PAL[pal][2]) }; added = added + 1 end
        end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.WHITE)
        local cols = PAL[pal][2]
        for _, c in ipairs(circles) do
            K.circle(bb, x + c[1], y + c[2], c[3], cols[(c[4] - 1) % #cols + 1])
            if c[3] > 30 then K.circle(bb, x + c[1], y + c[2], c[3] * 0.55, K.WHITE, math.max(2, math.floor(c[3] * 0.06))) end
        end
    end
    local function tap(tx, ty)
        local r = fits(tx, ty, G.bw, G.bh)
        if r >= 6 then circles[#circles + 1] = { tx, ty, r, math.random(#PAL[pal][2]) } end
        G.set(#circles .. " circles"); G.redraw()
    end
    G = K.game{ title = "Circle Packing", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() circles = {}; add(12, 220); add(80, 90); G.set(#circles .. " circles"); G.redraw(true) end },
          { text = "Grow +100", callback = function() add(100, 60); G.set(#circles .. " circles"); G.redraw() end },
          { text = "Palette…", callback = function() local o = {} for i, p in ipairs(PAL) do o[i] = p[1] end K.choose("Palette", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.redraw(true) end) end },
          { text = "Clear", callback = function() circles = {}; G.set("Tap to drop circles"); G.redraw(true) end } } } }
    add(12, 220); add(80, 90)
    G.set("Tap to drop the largest circle that fits"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_circlepack", is_doc_only = false }
