-- Cellular Automata: Elementary 1-D cellular automata (Rule 30, 90, 110…) drawn in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.automata = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local rule, cs, randomStart, pal = 30, 6, false, 1
    local PALS = { { K.C.navy, K.C.lblue }, { K.C.red, K.C.lyellow }, { K.C.green, K.WHITE }, { K.C.purple, K.C.lpink }, { K.BLACK, K.WHITE } }
    local G, pad
    local function draw()
        local c = pad.canvas
        local n = math.floor(W / cs)
        local row = {}
        for i = 1, n do row[i] = randomStart and math.random(0, 1) or 0 end
        if not randomStart then row[math.floor(n / 2)] = 1 end
        local fg, bg = PALS[pal][1], PALS[pal][2]
        pad:clear(bg)
        for y = 0, math.floor(H / cs) - 1 do
            for i = 1, n do if row[i] == 1 then K.fill(c, (i - 1) * cs, y * cs, cs, cs, y % 40 < 20 and fg or K.SEQ[(math.floor(y / 20) % #K.SEQ) + 1]) end end
            local nr = {}
            for i = 1, n do
                local l, m, r = row[(i - 2) % n + 1], row[i], row[i % n + 1]
                nr[i] = math.floor(rule / 2 ^ (l * 4 + m * 2 + r)) % 2
            end
            row = nr
        end
    end
    pad = K.drawpad(W, H, K.WHITE, {})
    local function redo() draw(); G.set("Rule " .. rule .. (randomStart and " (random start)" or "")); G.redraw() end
    G = K.game{ title = "Cellular Automata", color = K.C.navy, board_widget = pad, on_close = on_close, rows = {
        { { text = "Rule −", callback = function() rule = (rule - 1) % 256; redo() end }, { text = "Rule +", callback = function() rule = (rule + 1) % 256; redo() end },
          { text = "Rule…", callback = function() K.input("Rule 0–255", "30, 90, 110, 184…", function(t) rule = K.clamp(tonumber(t) or rule, 0, 255); redo() end, tostring(rule), true) end },
          { text = "Famous", callback = function() K.choose("Famous rules", { "30 chaos", "90 Sierpinski", "110 universal", "45", "73", "150", "184 traffic" }, function(_, t) rule = tonumber(t:match("%d+")); redo() end) end } },
        { { text = "Start: " .. "dot/random", callback = function() randomStart = not randomStart; redo() end }, { text = "Colours", callback = function() pal = pal % #PALS + 1; redo() end },
          { text = "Zoom", callback = function() cs = cs == 6 and 3 or (cs == 3 and 10 or 6); redo() end }, { text = "Save", callback = function() pad:save("automata") end } } } }
    draw(); G.set("Rule " .. rule); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_automata", is_doc_only = false }
