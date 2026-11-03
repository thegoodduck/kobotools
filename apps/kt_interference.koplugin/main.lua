-- Wave Interference: Ripples from two or three sources overlap into bright and dark bands; tap to move a source
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.interference = function(on_close)
    local K = require("ktkit")
    local st = K.settings("interference")
    local srcs = st:readSetting("srcs") or { { 0.35, 0.5 }, { 0.65, 0.5 } }
    local wl = st:readSetting("wl", 40)
    local nextSrc = 1
    local G
    local function save() st:saveSetting("srcs", srcs); st:saveSetting("wl", wl); st:flush() end
    local function paint(bb, x, y, w, h)
        local B = 5
        local cache = {}
        for py = 0, h - 1, B do
            for px = 0, w - 1, B do
                local a = 0
                for _, s in ipairs(srcs) do local d = math.sqrt((px - s[1] * w) ^ 2 + (py - s[2] * h) ^ 2); a = a + math.cos(d / wl * 2 * math.pi) end
                local v = (a / #srcs + 1) / 2
                local q = math.floor(v * 15)
                if not cache[q] then local t = q / 15; cache[q] = K.rgb(math.floor(10 + 40 * t), math.floor(40 + 200 * t), math.floor(90 + 165 * t)) end
                K.fill(bb, x + px, y + py, B, B, cache[q])
            end
        end
        for i, s in ipairs(srcs) do K.circle(bb, x + s[1] * w, y + s[2] * h, 12, i == nextSrc and K.C.yellow or K.WHITE) end
    end
    local function tap(tx, ty) srcs[nextSrc] = { tx / G.bw, ty / G.bh }; nextSrc = nextSrc % #srcs + 1; save(); G.redraw() end
    G = K.game{ title = "Wave Interference", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "2 sources", callback = function() srcs = { { 0.35, 0.5 }, { 0.65, 0.5 } }; nextSrc = 1; save(); G.redraw(true) end },
          { text = "3 sources", callback = function() srcs = { { 0.3, 0.6 }, { 0.7, 0.6 }, { 0.5, 0.3 } }; nextSrc = 1; save(); G.redraw(true) end },
          { text = "Shorter waves", callback = function() wl = math.max(12, wl - 8); save(); G.redraw(true) end },
          { text = "Longer waves", callback = function() wl = math.min(120, wl + 8); save(); G.redraw(true) end } } } }
    G.set("Bright = waves add up, dark = they cancel · tap to move the yellow source"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_interference", is_doc_only = false }
