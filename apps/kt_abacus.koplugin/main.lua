-- Abacus: A colourful soroban abacus: tap beads to count, with practice numbers to set
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.abacus = function(on_close)
    local K = require("ktkit")
    K.seed()
    local RODS = 11
    local heaven, earth = {}, {}
    for i = 1, RODS do heaven[i], earth[i] = false, 0 end
    local target
    local G
    local BEAD = { K.C.red, K.C.orange, K.C.yellow, K.C.green, K.C.teal, K.C.blue, K.C.purple, K.C.pink, K.C.brown, K.C.navy, K.C.lime }
    local function value()
        local v = 0
        for i = 1, RODS do v = v * 10 + (heaven[i] and 5 or 0) + earth[i] end
        return v
    end
    local function geom(w, h)
        local rw = math.floor((w - 40) / RODS)
        local top, beam, bottom = 60, 60 + math.floor(h * 0.22), h - 60
        return rw, top, beam, bottom
    end
    local function paint(bb, x, y, w, h)
        local rw, top, beam, bottom = geom(w, h)
        local ox = x + math.floor((w - rw * RODS) / 2)
        K.fill(bb, x, y, w, h, K.rgb(0xF4, 0xEC, 0xDC))
        K.rrect(bb, ox - 20, y + top - 30, rw * RODS + 40, bottom - top + 60, K.rgb(0x8B, 0x55, 0x2A), 16)
        K.fill(bb, ox, y + top, rw * RODS, bottom - top, K.rgb(0xFF, 0xF8, 0xEC))
        local bh = math.floor(math.min(rw * 0.55, (bottom - beam) / 6.5))
        local bw = math.floor(rw * 0.86)
        for i = 1, RODS do
            local cx = ox + (i - 0.5) * rw
            K.fill(bb, cx - 3, y + top, 6, bottom - top, K.rgb(0x60, 0x40, 0x20))
            local col = BEAD[(RODS - i) % #BEAD + 1]
            -- heaven bead: down (touching beam) when active
            local hy = heaven[i] and (beam - bh - 8) or (top + 6)
            K.rrect(bb, cx - bw / 2, y + hy, bw, bh, col, math.floor(bh / 2))
            K.fill(bb, cx - bw / 2 + 8, y + hy + 6, bw - 16, 4, K.WHITE)
            -- earth beads: active ones pushed up to the beam
            for k = 1, 4 do
                local by
                if k <= earth[i] then by = beam + 14 + (k - 1) * (bh + 4)
                else by = bottom - 6 - (4 - k + 1) * (bh + 4) end
                K.rrect(bb, cx - bw / 2, y + by, bw, bh, col, math.floor(bh / 2))
                K.fill(bb, cx - bw / 2 + 8, y + by + 6, bw - 16, 4, K.WHITE)
            end
            K.drawText(bb, (heaven[i] and 5 or 0) + earth[i], 26, cx - rw / 2, y + bottom + 24, rw, 32, K.DARK, true)
        end
        K.fill(bb, ox, y + beam, rw * RODS, 10, K.rgb(0x60, 0x40, 0x20))
        for i = 1, RODS do if (RODS - i) % 3 == 0 then K.circle(bb, ox + (i - 0.5) * rw, y + beam + 5, 5, K.WHITE) end end
        K.drawText(bb, tostring(value()), 40, x, y + 4, w, 50, K.C.navy, true)
    end
    local function status()
        if target then G.set(value() == target and ("✓ " .. target .. " set correctly! Tap New number") or ("Set the number " .. target))
        else G.set("Upper beads are worth 5, lower beads 1. Tap a bead to move it") end
    end
    local function tap(tx, ty)
        local rw, top, beam, bottom = geom(G.bw, G.bh)
        local ox = math.floor((G.bw - rw * RODS) / 2)
        local i = math.floor((tx - ox) / rw) + 1
        if i < 1 or i > RODS or ty < top or ty > bottom then return end
        if ty < beam then heaven[i] = not heaven[i]
        else
            local bh = math.floor(math.min(rw * 0.55, (bottom - beam) / 6.5))
            -- which bead slot was tapped (1 nearest the beam)
            local k
            local best = 1e9
            for kk = 1, 4 do
                local by = kk <= earth[i] and (beam + 14 + (kk - 1) * (bh + 4)) or (bottom - 6 - (4 - kk + 1) * (bh + 4))
                local d = math.abs(ty - (by + bh / 2))
                if d < best then best, k = d, kk end
            end
            if k <= earth[i] then earth[i] = k - 1 else earth[i] = k end
        end
        status(); G.redraw()
    end
    G = K.game{ title = "Abacus", color = K.C.brown, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Clear", callback = function() for i = 1, RODS do heaven[i], earth[i] = false, 0 end status(); G.redraw() end },
          { text = "New number", callback = function() target = math.random(10, 10 ^ math.random(2, 6)); status(); G.redraw() end },
          { text = "Show it", callback = function() if target then local v = target for i = RODS, 1, -1 do local d = v % 10; v = math.floor(v / 10); heaven[i] = d >= 5; earth[i] = d % 5 end status(); G.redraw() end end },
          { text = "Help", callback = function() K.viewer("Abacus", "This is a Japanese soroban. Each rod is one digit: the rightmost rod is ones, then tens, hundreds…\n\nAn upper bead pushed down to the beam is worth 5; each lower bead pushed up to the beam is worth 1. So a rod can show 0 to 9.\n\nTap an upper bead to move it. Tap a lower bead to push it (and the ones above it) up to the beam, or tap a raised bead to drop it and those below.\n\nWhite dots on the beam mark every third rod (thousands separators). Use New number to practise.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_abacus", is_doc_only = false }
