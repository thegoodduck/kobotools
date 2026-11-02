-- Colour Mixer: Mix RGB colours on the colour screen; hex, HSL and harmonies
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.colormixer = function(on_close)
    local K = require("ktkit")
    local st = K.settings("colormixer")
    local rgb = st:readSetting("rgb") or { 230, 80, 40 }
    local G
    local function hex() return string.format("#%02X%02X%02X", rgb[1], rgb[2], rgb[3]) end
    local function hsl()
        local r, g, b = rgb[1] / 255, rgb[2] / 255, rgb[3] / 255
        local mx, mn = math.max(r, g, b), math.min(r, g, b)
        local l = (mx + mn) / 2
        local h, s = 0, 0
        if mx ~= mn then
            local d = mx - mn
            s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
            if mx == r then h = (g - b) / d + (g < b and 6 or 0) elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
            h = h * 60
        end
        return h, s, l
    end
    local function fromHsl(h, s, l)
        local function f(n)
            local k = (n + h / 30) % 12
            local a = s * math.min(l, 1 - l)
            return math.floor(255 * (l - a * math.max(-1, math.min(k - 3, 9 - k, 1))) + 0.5)
        end
        return { f(0), f(8), f(4) }
    end
    local function upd() st:saveSetting("rgb", rgb); st:flush(); local h, s, l = hsl(); G.set(string.format("%s   HSL %d° %d%% %d%%", hex(), h, s * 100, l * 100)); G.redraw() end
    local function paint(bb, x, y, w, h)
        local sw = math.floor(h * 0.45)
        K.rbox(bb, x, y, w, sw, K.rgb(rgb[1], rgb[2], rgb[3]), K.BLACK, 3, 20)
        local hh, ss, ll = hsl()
        local harm = { { "Complement", 180 }, { "Triad 1", 120 }, { "Triad 2", 240 }, { "Analog −30", -30 }, { "Analog +30", 30 } }
        local cw = math.floor(w / #harm)
        for i, hm in ipairs(harm) do
            local c = fromHsl((hh + hm[2]) % 360, ss, ll)
            K.rbox(bb, x + (i - 1) * cw + 6, y + sw + 20, cw - 12, math.floor(h * 0.2), K.rgb(c[1], c[2], c[3]), K.BLACK, 2, 12)
            K.drawText(bb, hm[1], 24, x + (i - 1) * cw, y + sw + 24 + math.floor(h * 0.2), cw, 36, K.BLACK)
        end
        -- channel bars
        local by = y + sw + math.floor(h * 0.2) + 80
        local bh = math.floor((h - (by - y)) / 3) - 10
        local cols = { K.C.red, K.C.green, K.C.blue }
        for i = 1, 3 do
            local yy = by + (i - 1) * (bh + 10)
            K.box(bb, x, yy, w, bh, K.WHITE, K.BLACK, 2)
            K.fill(bb, x + 2, yy + 2, math.floor((w - 4) * rgb[i] / 255), bh - 4, cols[i])
            K.drawText(bb, tostring(rgb[i]), 30, x, yy, w, bh, K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        local sw = math.floor(G.bh * 0.45)
        local by = sw + math.floor(G.bh * 0.2) + 80
        local bh = math.floor((G.bh - by) / 3) - 10
        if ty >= by then
            local i = math.floor((ty - by) / (bh + 10)) + 1
            if i >= 1 and i <= 3 then rgb[i] = K.clamp(math.floor(tx / G.bw * 255 + 0.5), 0, 255); upd() end
        elseif ty > sw then
            local hh, ss, ll = hsl()
            local offs = { 180, 120, 240, -30, 30 }
            local i = math.floor(tx / (G.bw / 5)) + 1
            if offs[i] then rgb = fromHsl((hh + offs[i]) % 360, ss, ll); upd() end
        end
    end
    local function step(i, d) return function() rgb[i] = K.clamp(rgb[i] + d, 0, 255); upd() end end
    G = K.game{ title = "Colour Mixer", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "R−", bg = K.C.lred, callback = step(1, -15) }, { text = "R+", bg = K.C.lred, callback = step(1, 15) },
          { text = "G−", bg = K.C.lgreen, callback = step(2, -15) }, { text = "G+", bg = K.C.lgreen, callback = step(2, 15) },
          { text = "B−", bg = K.C.lblue, callback = step(3, -15) }, { text = "B+", bg = K.C.lblue, callback = step(3, 15) } },
        { { text = "Hex…", callback = function() K.input("Hex colour", "#RRGGBB", function(t)
            local r, g, b = t:match("#?(%x%x)(%x%x)(%x%x)")
            if r then rgb = { tonumber(r, 16), tonumber(g, 16), tonumber(b, 16) }; upd() end end, hex()) end },
          { text = "Random", callback = function() rgb = { math.random(0, 255), math.random(0, 255), math.random(0, 255) }; upd() end },
          { text = "Lighter", callback = function() local h, s, l = hsl(); rgb = fromHsl(h, s, math.min(1, l + 0.08)); upd() end },
          { text = "Darker", callback = function() local h, s, l = hsl(); rgb = fromHsl(h, s, math.max(0, l - 0.08)); upd() end } },
    } }
    upd(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_colormixer", is_doc_only = false }
