-- Ulam Spiral: Prime numbers on a number spiral reveal surprising diagonal patterns, in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ulam = function(on_close)
    local K = require("ktkit")
    local L = K.layout(1)
    local W, H = L.bw, L.avail
    local cs, colorMode = 6, 1
    local G, pad
    local function isPrime(n) if n < 2 then return false end if n % 2 == 0 then return n == 2 end for d = 3, math.floor(math.sqrt(n)), 2 do if n % d == 0 then return false end end return true end
    local function draw()
        local c = pad.canvas
        pad:clear(K.C.navy)
        local x, y = math.floor(W / cs / 2), math.floor(H / cs / 2)
        local dx, dy = 1, 0
        local seg, segLen, turned = 0, 1, 0
        local maxN = math.floor(W / cs) * math.floor(H / cs)
        for n = 1, maxN do
            if isPrime(n) then
                local col = colorMode == 1 and K.SEQ[(n % 6) + 1] or (colorMode == 2 and K.C.yellow or K.SEQ[math.min(#K.SEQ, math.floor(math.log(n) / math.log(10) * 3) + 1)])
                K.fill(c, x * cs, y * cs, cs - (cs > 3 and 1 or 0), cs - (cs > 3 and 1 or 0), col)
            end
            x, y = x + dx, y + dy
            seg = seg + 1
            if seg == segLen then
                seg = 0
                dx, dy = -dy, dx
                turned = turned + 1
                if turned % 2 == 0 then segLen = segLen + 1 end
            end
        end
    end
    pad = K.drawpad(W, H, K.WHITE, {})
    local function redo() K.work("Finding primes…", draw, function() G.set(string.format("Cell %d px — colours: %s", cs, ({ "by n mod 6", "gold", "by size" })[colorMode])); G.redraw(true) end) end
    G = K.game{ title = "Ulam Spiral", color = K.C.navy, board_widget = pad, on_close = on_close, rows = {
        { { text = "Zoom", callback = function() cs = cs == 6 and 3 or (cs == 3 and 12 or 6); redo() end }, { text = "Colours", callback = function() colorMode = colorMode % 3 + 1; redo() end },
          { text = "Save PNG", callback = function() pad:save("ulam") end } } } }
    draw(); G.set("Primes along a square spiral starting from 1 in the middle"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ulam", is_doc_only = false }
