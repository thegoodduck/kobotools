-- Quilt Blocks: Classic patchwork blocks — log cabin, flying geese, pinwheel, Ohio star — arranged into a colour quilt
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.quiltblocks = function(on_close)
    local K = require("ktkit")
    local st = K.settings("quiltblocks")
    local s = st:readSetting("s") or { block = 1, pal = 1, n = 4 }
    local BLOCKS = { "Pinwheel", "Log cabin", "Flying geese", "Ohio star", "Hourglass" }
    local PALS = { { "Scrappy", { K.C.red, K.C.blue, K.C.yellow, K.C.green, K.C.lpink, K.C.lblue } }, { "Blue & white", { K.C.navy, K.C.blue, K.C.lblue, K.WHITE } }, { "Autumn", { K.C.brown, K.C.orange, K.C.red, K.C.lyellow } }, { "Pastel", { K.C.lpink, K.C.lgreen, K.C.lblue, K.C.lyellow, K.C.lpurple } } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function tri(bb, a, b, c, col) K.poly(bb, { a[1], a[2], b[1], b[2], c[1], c[2] }, col) end
    local function block(bb, x, y, S, k, P, bi)
        local c1, c2, c3 = P[(bi) % #P + 1], P[(bi + 1) % #P + 1], P[(bi + 2) % #P + 1]
        K.fill(bb, x, y, S, S, K.WHITE)
        if k == 1 then
            local h = S / 2
            for q = 0, 3 do
                local ox, oy = x + (q % 2) * h, y + math.floor(q / 2) * h
                K.fill(bb, ox, oy, h, h, c2)
                if q == 0 then tri(bb, { ox, oy }, { ox + h, oy }, { ox + h, oy + h }, c1)
                elseif q == 1 then tri(bb, { ox + h, oy }, { ox + h, oy + h }, { ox, oy + h }, c1)
                elseif q == 2 then tri(bb, { ox, oy }, { ox, oy + h }, { ox + h, oy }, c1)
                else tri(bb, { ox, oy + h }, { ox + h, oy + h }, { ox, oy }, c1) end
            end
        elseif k == 2 then
            local strip = S / 9
        local cx, cy = x + S / 2, y + S / 2
        for r = 4, 1, -1 do
            local outer = strip / 2 + r * strip
            local light, dark = P[(r) % #P + 1], P[(r + 2) % #P + 1]
            K.fill(bb, cx - outer, cy - outer, outer * 2, outer * 2, light)
            K.fill(bb, cx - outer, cy + outer - strip, outer * 2, strip, dark)
            K.fill(bb, cx + outer - strip, cy - outer, strip, outer * 2, dark)
        end
        K.fill(bb, cx - strip / 2, cy - strip / 2, strip, strip, K.C.red)
    elseif k == 3 then
            local n = 4
            local hh = S / n
            for r = 0, n - 1 do
                K.fill(bb, x, y + r * hh, S, hh, c2)
                tri(bb, { x, y + r * hh + hh }, { x + S / 2, y + r * hh }, { x + S, y + r * hh + hh }, P[(bi + r) % #P + 1])
            end
        elseif k == 4 then
            local t = S / 3
            K.fill(bb, x, y, S, S, c3)
            K.fill(bb, x + t, y + t, t, t, c1)
            for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { 2, 1 }, { 1, 2 } }) do
                local ox, oy = x + d[1] * t, y + d[2] * t
                local cx, cy = ox + t / 2, oy + t / 2
                tri(bb, { ox, oy }, { ox + t, oy }, { cx, cy }, d[2] == 0 and c1 or c2)
                tri(bb, { ox + t, oy }, { ox + t, oy + t }, { cx, cy }, d[1] == 2 and c1 or c2)
                tri(bb, { ox, oy + t }, { ox + t, oy + t }, { cx, cy }, d[2] == 2 and c1 or c2)
                tri(bb, { ox, oy }, { ox, oy + t }, { cx, cy }, d[1] == 0 and c1 or c2)
            end
        else
            local cx, cy = x + S / 2, y + S / 2
            tri(bb, { x, y }, { x + S, y }, { cx, cy }, c1); tri(bb, { x, y + S }, { x + S, y + S }, { cx, cy }, c1)
            tri(bb, { x, y }, { x, y + S }, { cx, cy }, c2); tri(bb, { x + S, y }, { x + S, y + S }, { cx, cy }, c2)
        end
        K.border(bb, x, y, S, S, 1, K.rgb(0xA0, 0xA0, 0xA0))
    end
    local function paint(bb, x, y, w, h)
        local P = PALS[s.pal][2]
        local S = math.floor(math.min(w - 40, h - 40) / s.n)
        local ox, oy = x + (w - S * s.n) / 2, y + (h - S * s.n) / 2
        K.fill(bb, x, y, w, h, K.rgb(0xF0, 0xEA, 0xDC))
        for r = 0, s.n - 1 do for c = 0, s.n - 1 do block(bb, ox + c * S, oy + r * S, S, s.block, P, r + c) end end
        K.border(bb, ox - 10, oy - 10, S * s.n + 20, S * s.n + 20, 10, P[1])
    end
    G = K.game{ title = "Quilt Blocks", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Block…", callback = function() K.choose("Block pattern", BLOCKS, function(i) s.block = i; save(); G.set(BLOCKS[i]); G.redraw(true) end) end },
          { text = "Fabrics…", callback = function() local o = {} for i, p in ipairs(PALS) do o[i] = p[1] end K.choose("Fabrics", o, function(i) s.pal = i; save(); G.redraw(true) end) end },
          { text = "Bigger quilt", callback = function() s.n = s.n % 6 + 2; save(); G.redraw(true) end } } } }
    G.set(BLOCKS[s.block]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_quiltblocks", is_doc_only = false }
