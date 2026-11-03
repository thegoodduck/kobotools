-- Logic Gates: Interactive digital circuits: tap inputs to switch them and watch signals flow through gates
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.logicgates = function(on_close)
    local K = require("ktkit")
    local CIRCUITS = {
        { "Basic gates", { "A", "B" }, {
            { "and", "AND", { "A", "B" }, 2, 1 }, { "or", "OR", { "A", "B" }, 2, 2 }, { "xor", "XOR", { "A", "B" }, 2, 3 }, { "nand", "NAND", { "A", "B" }, 2, 4 }, { "nor", "NOR", { "A", "B" }, 2, 5 }, { "notA", "NOT", { "A" }, 2, 6 } },
          { "and", "or", "xor", "nand", "nor", "notA" } },
        { "Half adder", { "A", "B" }, { { "S", "XOR", { "A", "B" }, 2, 1 }, { "C", "AND", { "A", "B" }, 2, 3 } }, { "S", "C" } },
        { "Full adder", { "A", "B", "Cin" }, {
            { "x1", "XOR", { "A", "B" }, 2, 1 }, { "a1", "AND", { "A", "B" }, 2, 3 }, { "S", "XOR", { "x1", "Cin" }, 3, 1 }, { "a2", "AND", { "x1", "Cin" }, 3, 2 }, { "Cout", "OR", { "a1", "a2" }, 4, 3 } },
          { "S", "Cout" } },
        { "2-to-1 multiplexer", { "A", "B", "Sel" }, {
            { "n", "NOT", { "Sel" }, 2, 3 }, { "a1", "AND", { "A", "n" }, 3, 1 }, { "a2", "AND", { "B", "Sel" }, 3, 3 }, { "Out", "OR", { "a1", "a2" }, 4, 2 } },
          { "Out" } },
        { "Majority vote", { "A", "B", "C" }, {
            { "ab", "AND", { "A", "B" }, 2, 1 }, { "ac", "AND", { "A", "C" }, 2, 2 }, { "bc", "AND", { "B", "C" }, 2, 3 }, { "o1", "OR", { "ab", "ac" }, 3, 1 }, { "Out", "OR", { "o1", "bc" }, 4, 2 } },
          { "Out" } },
        { "Equality (A = B)", { "A", "B" }, { { "x", "XOR", { "A", "B" }, 2, 1 }, { "Eq", "NOT", { "x" }, 3, 1 } }, { "Eq" } },
    }
    local st = K.settings("logicgates")
    local ci = st:readSetting("ci", 1)
    local inputs = {}
    local G
    local GCOL = { AND = K.C.blue, OR = K.C.green, XOR = K.C.purple, NAND = K.C.navy, NOR = K.C.teal, NOT = K.C.orange }
    local function evalAll()
        local v = {}
        local c = CIRCUITS[ci]
        for _, n in ipairs(c[2]) do v[n] = inputs[n] and true or false end
        for _, g in ipairs(c[3]) do
            local a, b = v[g[3][1]], v[g[3][2]]
            local t = g[2]
            local r
            if t == "AND" then r = a and b elseif t == "OR" then r = a or b elseif t == "XOR" then r = a ~= b
            elseif t == "NAND" then r = not (a and b) elseif t == "NOR" then r = not (a or b) else r = not a end
            v[g[1]] = r and true or false
        end
        return v
    end
    local function layout(w, h)
        local c = CIRCUITS[ci]
        local cols = 5
        local cw = math.floor(w / cols)
        local rows = math.max(#c[2], 6)
        local rh = math.floor((h - 60) / rows)
        local pos = {}
        for i, n in ipairs(c[2]) do pos[n] = { cw * 0.5, 40 + (i - 0.5) * rh * (rows / #c[2]) } end
        for _, g in ipairs(c[3]) do pos[g[1]] = { cw * (g[4] - 0.5), 40 + (g[5] - 0.5) * rh } end
        return pos, cw, rh
    end
    local function paint(bb, x, y, w, h)
        local c = CIRCUITS[ci]
        local v = evalAll()
        local pos, cw, rh = layout(w, h)
        local gw, gh = math.floor(cw * 0.62), math.floor(math.min(rh * 0.7, 110))
        -- wires
        for _, g in ipairs(c[3]) do
            local p = pos[g[1]]
            for k, src in ipairs(g[3]) do
                local s = pos[src]
                local on = v[src]
                local col = on and K.C.green or K.LIGHT
                local x1, y1 = x + s[1] + gw / 2, y + s[2]
                local x2, y2 = x + p[1] - gw / 2, y + p[2] + (#g[3] == 2 and (k == 1 and -gh / 4 or gh / 4) or 0)
                local mx = (x1 + x2) / 2 + (k - 1.5) * 14
                K.line(bb, x1, y1, mx, y1, 6, col); K.line(bb, mx, y1, mx, y2, 6, col); K.line(bb, mx, y2, x2, y2, 6, col)
            end
        end
        -- inputs
        for _, n in ipairs(c[2]) do
            local p = pos[n]
            local on = v[n]
            K.rrect(bb, x + p[1] - gw / 2, y + p[2] - gh / 2, gw, gh, on and K.C.green or K.rgb(0xC8, 0xC8, 0xC8), 14)
            K.drawText(bb, n .. " = " .. (on and "1" or "0"), 30, x + p[1] - gw / 2, y + p[2] - gh / 2, gw, gh, on and K.WHITE or K.BLACK, true)
        end
        -- gates and outputs
        local isOut = {}
        for _, o in ipairs(c[4]) do isOut[o] = true end
        for _, g in ipairs(c[3]) do
            local p = pos[g[1]]
            local col = GCOL[g[2]] or K.DARK
            K.rrect(bb, x + p[1] - gw / 2, y + p[2] - gh / 2, gw, gh, col, (g[2] == "OR" or g[2] == "NOR" or g[2] == "XOR") and 30 or 10)
            K.drawText(bb, g[2], 26, x + p[1] - gw / 2, y + p[2] - gh / 2, gw, gh * 0.6, K.WHITE, true)
            K.drawText(bb, isOut[g[1]] and g[1] or "", 20, x + p[1] - gw / 2, y + p[2], gw, gh * 0.45, K.WHITE)
            if g[2]:sub(1, 1) == "N" then K.circle(bb, x + p[1] + gw / 2 + 8, y + p[2], 9, col) end
            if isOut[g[1]] then
                local lx = x + p[1] + gw / 2 + 50
                K.line(bb, x + p[1] + gw / 2, y + p[2], lx - 22, y + p[2], 6, v[g[1]] and K.C.green or K.LIGHT)
                K.circle(bb, lx, y + p[2], 24, v[g[1]] and K.C.yellow or K.DARK)
                K.drawTextL(bb, (v[g[1]] and "1" or "0"), 24, lx + 30, y + p[2] - 16, K.BLACK, true)
            end
        end
        K.drawText(bb, c[1], 30, x, y + 4, w, 36, K.C.navy, true)
    end
    local function tap(tx, ty)
        local c = CIRCUITS[ci]
        local pos, cw, rh = layout(G.bw, G.bh)
        local gw, gh = math.floor(cw * 0.62), math.floor(math.min(rh * 0.7, 110))
        for _, n in ipairs(c[2]) do
            local p = pos[n]
            if math.abs(tx - p[1]) < gw / 2 + 10 and math.abs(ty - p[2]) < gh / 2 + 10 then inputs[n] = not inputs[n]; G.redraw() return end
        end
    end
    local function truth()
        local c = CIRCUITS[ci]
        local n = #c[2]
        local lines = { table.concat(c[2], " ") .. "  |  " .. table.concat(c[4], " ") }
        local saved = inputs
        for m = 0, 2 ^ n - 1 do
            inputs = {}
            local row = {}
            for i, name in ipairs(c[2]) do local b = math.floor(m / 2 ^ (n - i)) % 2 == 1; inputs[name] = b; row[#row + 1] = (b and "1" or "0") .. string.rep(" ", #name - 1) end
            local v = evalAll()
            local outs = {}
            for _, o in ipairs(c[4]) do outs[#outs + 1] = (v[o] and "1" or "0") .. string.rep(" ", #o - 1) end
            lines[#lines + 1] = table.concat(row, " ") .. "  |  " .. table.concat(outs, " ")
        end
        inputs = saved
        K.viewer("Truth table: " .. c[1], table.concat(lines, "\n"), { mono = true, font_size = 30 })
    end
    G = K.game{ title = "Logic Gates", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Circuit…", callback = function() local o = {} for i, c in ipairs(CIRCUITS) do o[i] = c[1] end K.choose("Circuit", o, function(i) ci = i; inputs = {}; st:saveSetting("ci", i); st:flush(); G.redraw(true) end) end },
          { text = "Truth table", callback = truth },
          { text = "All off", callback = function() inputs = {}; G.redraw() end } } } }
    G.set("Tap the grey/green inputs on the left to switch them"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_logicgates", is_doc_only = false }
