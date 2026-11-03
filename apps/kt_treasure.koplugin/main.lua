-- Treasure Hunt: Dig for buried treasure using hot/cold colour hints. Levels with more treasure and fewer digs
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.treasure = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("treasure")
    local level = st:readSetting("level", 1)
    local N, treasures, dug, digs, found, G
    local function setup()
        N = math.min(12, 6 + math.floor(level / 2))
        local nt = math.min(5, 1 + math.floor((level - 1) / 3))
        treasures, dug = {}, {}
        for _ = 1, nt do
            local r, c
            repeat r, c = math.random(N), math.random(N) until not treasures[r * 100 + c]
            treasures[r * 100 + c] = true
        end
        digs = math.max(nt * 3, math.floor(N * 1.2) + nt * 2 - level)
        found = 0
    end
    local function total() local n = 0 for _ in pairs(treasures) do n = n + 1 end return n end
    local function nearest(r, c)
        local best = 99
        for k in pairs(treasures) do if not dug[k] or dug[k] ~= "gold" then local tr, tc = math.floor(k / 100), k % 100; best = math.min(best, math.max(math.abs(tr - r), math.abs(tc - c))) end end
        return best
    end
    local HEAT = { K.C.red, K.C.orange, K.C.yellow, K.C.lime, K.C.cyan, K.C.blue, K.C.navy }
    local function status()
        if found == total() then G.set("All treasure found on level " .. level .. "! → Next")
        elseif digs <= 0 then G.set("Out of digs! Treasure shown. Retry")
        else G.set(string.format("Level %d   treasure %d/%d   digs left %d", level, found, total(), digs)) end
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h - 80, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            local d = dug[r * 100 + c]
            if d == "gold" then K.fill(bb, ax, ay, gr.cell, gr.cell, K.C.yellow); K.drawText(bb, "$", math.floor(gr.cell * 0.7), ax, ay, gr.cell, gr.cell, K.C.brown, true)
            elseif d then K.fill(bb, ax, ay, gr.cell, gr.cell, HEAT[math.min(#HEAT, d)]); K.drawText(bb, d, math.floor(gr.cell * 0.45), ax, ay, gr.cell, gr.cell, K.WHITE, true)
            else
                K.fill(bb, ax, ay, gr.cell, gr.cell, (r + c) % 2 == 0 and K.C.lgreen or K.rgb(0xA8, 0xE0, 0xA0))
                if digs <= 0 and treasures[r * 100 + c] then K.drawText(bb, "$", math.floor(gr.cell * 0.6), ax, ay, gr.cell, gr.cell, K.C.red, true) end
            end
            K.border(bb, ax, ay, gr.cell, gr.cell, 1, K.WHITE)
        end end
        for i, col in ipairs(HEAT) do
            local bw = math.floor(w / #HEAT)
            K.fill(bb, x + (i - 1) * bw, y + h - 60, bw, 50, col)
            K.drawText(bb, i == 1 and "1 hot" or (i == #HEAT and (i .. "+ cold") or tostring(i)), 22, x + (i - 1) * bw, y + h - 60, bw, 50, K.WHITE, true)
        end
    end
    local function tap(tx, ty)
        if digs <= 0 or found == total() then return end
        local gr = K.grid(G.bw, G.bh - 80, N, N)
        local r, c = gr.hit(tx, ty)
        if not r or dug[r * 100 + c] then return end
        digs = digs - 1
        if treasures[r * 100 + c] then dug[r * 100 + c] = "gold"; found = found + 1
        else dug[r * 100 + c] = nearest(r, c) end
        if found == total() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(found == total() or digs <= 0)
    end
    setup()
    G = K.game{ title = "Treasure Hunt", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if found == total() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Retry", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Treasure Hunt", "Treasure is buried somewhere. Tap to dig. Each empty hole shows how far (in squares, diagonals count) the nearest remaining treasure is: red = right next to it, blue = far away. Find all the treasure before you run out of digs.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_treasure", is_doc_only = false }
