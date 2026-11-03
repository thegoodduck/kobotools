-- Ink Blots: Symmetric ink-blot pictures, Rorschach style, in black or rich colours: what do you see?
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.inkblot = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("inkblot")
    local col = st:readSetting("col", 1)
    local seed = os.time()
    local INKS = { { "Black ink", { K.BLACK } }, { "Red & black", { K.BLACK, K.C.red } }, { "Watercolour", { K.C.blue, K.C.purple, K.C.pink } }, { "Autumn", { K.C.brown, K.C.orange, K.C.red } } }
    local G
    local function hash(ix, iy, s) local n = math.sin(ix * 127.1 + iy * 311.7 + s * 74.7) * 43758.5453; return n - math.floor(n) end
    local function noise(px, py, s)
        local ix, iy = math.floor(px), math.floor(py)
        local fx, fy = px - ix, py - iy
        local ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        local a, b, c, d = hash(ix, iy, s), hash(ix + 1, iy, s), hash(ix, iy + 1, s), hash(ix + 1, iy + 1, s)
        return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xFA, 0xF7, 0xF0))
        local s = seed % 1000
        local inks = INKS[col][2]
        local B = 6
        local half = w / 2
        for py = 0, h - 1, B do
            for px = 0, half - 1, B do
                local u, v = px / half, (py - h / 2) / (h / 2)
                local n = noise(u * 3, v * 4, s) * 0.6 + noise(u * 7, v * 9, s + 1) * 0.3 + noise(u * 15, v * 18, s + 2) * 0.1
                local fall = 1 - (u * u * 0.9 + v * v * 0.7)
                local val = n * fall
                if val > 0.32 then
                    local c = inks[math.min(#inks, math.floor((val - 0.32) * 10) % #inks + 1)]
                    K.fill(bb, x + half - px - B, y + py, B, B, c)
                    K.fill(bb, x + half + px, y + py, B, B, c)
                end
            end
        end
    end
    G = K.game{ title = "Ink Blots", color = K.BLACK, paint = paint, on_close = on_close, rows = {
        { { text = "New blot", callback = function() seed = os.time() + math.random(1, 99999); G.redraw(true) end },
          { text = "Ink…", callback = function() local o = {} for i, v in ipairs(INKS) do o[i] = v[1] end K.choose("Ink", o, function(i) col = i; st:saveSetting("col", i); st:flush(); G.redraw(true) end) end } } } }
    G.set("Folded-paper symmetry · what do you see?"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_inkblot", is_doc_only = false }
