-- Grid Art: Mondrian-style compositions of bold rectangles; tap a block to recolour it
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mondrian = function(on_close)
    local K = require("ktkit")
    K.seed()
    local PAL = {
        { "Classic", { K.C.red, K.C.blue, K.C.yellow, K.WHITE, K.WHITE, K.WHITE, K.WHITE } },
        { "Pastel", { K.C.lpink, K.C.lblue, K.C.lyellow, K.C.lgreen, K.WHITE, K.WHITE } },
        { "Sunset", { K.C.orange, K.C.red, K.C.purple, K.C.yellow, K.C.lorange, K.WHITE } },
        { "Forest", { K.C.green, K.C.teal, K.C.lgreen, K.C.brown, K.C.lbrown, K.WHITE } },
    }
    local st = K.settings("mondrian")
    local pal = st:readSetting("pal", 1)
    local depth = st:readSetting("depth", 4)
    local rects, G
    local function gen(w, h)
        rects = {}
        local function split(x, y, rw, rh, d)
            if d <= 0 or (rw < 140 and rh < 140) or (d < depth - 1 and math.random() < 0.18) then
                rects[#rects + 1] = { x, y, rw, rh, math.random(#PAL[pal][2]) }
                return
            end
            local vert = rw > rh * 1.3 or (rh <= rw * 1.3 and math.random() < 0.5)
            if vert and rw >= 140 then
                local cut = math.floor(rw * (0.3 + math.random() * 0.4))
                split(x, y, cut, rh, d - 1); split(x + cut, y, rw - cut, rh, d - 1)
            elseif rh >= 140 then
                local cut = math.floor(rh * (0.3 + math.random() * 0.4))
                split(x, y, rw, cut, d - 1); split(x, y + cut, rw, rh - cut, d - 1)
            else rects[#rects + 1] = { x, y, rw, rh, math.random(#PAL[pal][2]) } end
        end
        split(0, 0, w, h, depth)
    end
    local function paint(bb, x, y, w, h)
        if not rects then gen(w, h) end
        K.fill(bb, x, y, w, h, K.BLACK)
        local t = 7
        for _, r in ipairs(rects) do
            K.fill(bb, x + r[1] + t, y + r[2] + t, r[3] - 2 * t, r[4] - 2 * t, PAL[pal][2][r[5]])
        end
    end
    local function tap(tx, ty)
        for _, r in ipairs(rects or {}) do
            if tx >= r[1] and tx < r[1] + r[3] and ty >= r[2] and ty < r[2] + r[4] then r[5] = r[5] % #PAL[pal][2] + 1; G.redraw(); return end
        end
    end
    G = K.game{ title = "Grid Art", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() rects = nil; G.redraw(true) end },
          { text = "Simpler", callback = function() depth = math.max(2, depth - 1); st:saveSetting("depth", depth); st:flush(); rects = nil; G.set("Detail " .. depth); G.redraw(true) end },
          { text = "Busier", callback = function() depth = math.min(8, depth + 1); st:saveSetting("depth", depth); st:flush(); rects = nil; G.set("Detail " .. depth); G.redraw(true) end },
          { text = "Palette…", callback = function() local o = {} for i, p in ipairs(PAL) do o[i] = p[1] end K.choose("Palette", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); rects = nil; G.set(PAL[i][1]); G.redraw(true) end) end } } } }
    G.set("Tap a block to change its colour"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mondrian", is_doc_only = false }
