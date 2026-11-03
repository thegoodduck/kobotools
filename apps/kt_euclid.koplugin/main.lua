-- Euclid's Algorithm: Find the greatest common divisor by tiling a rectangle with squares; LCM and every step shown
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.euclid = function(on_close)
    local K = require("ktkit")
    local st = K.settings("euclid")
    local a, b = st:readSetting("a", 42), st:readSetting("b", 30)
    local G
    local function gcd(p, q) while q ~= 0 do p, q = q, p % q end return p end
    local function paint(bb, x, y, w, h)
        local W, H = math.max(a, b), math.min(a, b)
        local sc = math.min((w - 40) / W, (h * 0.55) / H)
        local ox, oy = x + (w - W * sc) / 2, y + 20
        local steps = {}
        local px, py, rw, rh = 0, 0, W, H
        local k = 0
        while rw > 0 and rh > 0 do
            k = k + 1
            local col = K.SEQ[(k - 1) % #K.SEQ + 1]
            if rw >= rh then
                local n = math.floor(rw / rh)
                for i = 0, n - 1 do K.rbox(bb, ox + (px + i * rh) * sc, oy + py * sc, rh * sc, rh * sc, col, K.WHITE, 2, 2) end
                steps[#steps + 1] = string.format("%d = %d × %d + %d", rw, n, rh, rw % rh)
                px = px + n * rh; rw = rw - n * rh
            else
                local n = math.floor(rh / rw)
                for i = 0, n - 1 do K.rbox(bb, ox + px * sc, oy + (py + i * rw) * sc, rw * sc, rw * sc, col, K.WHITE, 2, 2) end
                steps[#steps + 1] = string.format("%d = %d × %d + %d", rh, n, rw, rh % rw)
                py = py + n * rw; rh = rh - n * rw
            end
            if k > 40 then break end
        end
        local g = gcd(a, b)
        local ty = oy + H * sc + 30
        K.drawText(bb, string.format("gcd(%d, %d) = %d   ·   lcm = %s", a, b, g, K.fmt(a / g * b, 0)), 34, x, ty, w, 46, K.C.navy, true)
        K.drawText(bb, "The smallest squares (" .. g .. "×" .. g .. ") tile the whole rectangle exactly", 22, x, ty + 50, w, 30, K.DARK)
        for i, s in ipairs(steps) do
            local yy = ty + 90 + (i - 1) * 34
            if yy > y + h - 30 then break end
            K.drawTextL(bb, s, 24, x + w / 2 - 160, yy, K.SEQ[(i - 1) % #K.SEQ + 1], true)
        end
    end
    G = K.game{ title = "Euclid's Algorithm", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Numbers…", callback = function() K.form("Two whole numbers", { { "a", a, num = true }, { "b", b, num = true } }, function(v)
              local p, q = math.floor(tonumber(v[1]) or 0), math.floor(tonumber(v[2]) or 0)
              if p >= 1 and q >= 1 and p <= 100000 and q <= 100000 then a, b = p, q; st:saveSetting("a", a); st:saveSetting("b", b); st:flush(); G.redraw(true) end
          end) end },
          { text = "Random", callback = function() K.seed(); a, b = math.random(10, 150), math.random(10, 150); G.redraw(true) end },
          { text = "Fibonacci pair", callback = function() a, b = 89, 55; G.redraw(true) end } } } }
    G.set("Each colour is one division step"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_euclid", is_doc_only = false }
