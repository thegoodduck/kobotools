-- Sequence Memory: Memorise a growing colour sequence, then repeat it
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.seqmemory = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("seqmemory")
    local best = st:readSetting("best", 0)
    local seq, input, phase, G -- phase: "show" | "input" | "fail"
    local COLS = { K.C.red, K.C.blue, K.C.green, K.C.yellow, K.C.purple, K.C.orange }
    local NAMES = { "red", "blue", "green", "yellow", "purple", "orange" }
    local function newRound() seq[#seq + 1] = math.random(6); input = {}; phase = "show" end
    local function reset() seq = {}; newRound(); newRound(); newRound() end
    local function status()
        if phase == "show" then G.set("Memorise " .. #seq .. " colours, then tap Ready   (best " .. best .. ")")
        elseif phase == "input" then G.set("Repeat: " .. #input .. " / " .. #seq)
        else G.set("Wrong! You reached " .. (#seq - 1) .. ". Best " .. best) end
    end
    local function paint(bb, x, y, w, h)
        local top = math.floor(h * 0.45)
        if phase == "show" or phase == "fail" then
            local n = #seq
            local per = math.min(8, n)
            local cs = math.floor(math.min(w / per, top / math.ceil(n / per)) - 10)
            for i, c in ipairs(seq) do
                local col, row = (i - 1) % per, math.floor((i - 1) / per)
                K.rbox(bb, x + col * (cs + 10), y + row * (cs + 10), cs, cs, COLS[c], K.BLACK, 3, 14)
                K.drawText(bb, tostring(i), math.floor(cs * 0.4), x + col * (cs + 10), y + row * (cs + 10), cs, cs, K.WHITE, true)
            end
        else
            for i, c in ipairs(input) do
                local cs = math.floor(w / 12)
                K.rbox(bb, x + ((i - 1) % 12) * cs, y + math.floor((i - 1) / 12) * (cs + 6), cs - 6, cs - 6, COLS[c], K.BLACK, 2, 8)
            end
            K.drawText(bb, "?", 200, x, y, w, top, K.LIGHT, true)
        end
        local bw, bh = math.floor(w / 3), math.floor((h - top - 20) / 2)
        for i = 1, 6 do
            local bx, by = x + ((i - 1) % 3) * bw, y + top + 20 + math.floor((i - 1) / 3) * bh
            K.rbox(bb, bx + 8, by + 8, bw - 16, bh - 16, COLS[i], K.BLACK, 3, 30)
            K.drawText(bb, NAMES[i], 34, bx, by, bw, bh, K.WHITE, true)
        end
    end
    local function tap(tx, ty)
        local top = math.floor(G.bh * 0.45)
        if phase ~= "input" or ty < top + 20 then return end
        local bw, bh = math.floor(G.bw / 3), math.floor((G.bh - top - 20) / 2)
        local i = math.floor((ty - top - 20) / bh) * 3 + math.floor(tx / bw) + 1
        if i < 1 or i > 6 then return end
        input[#input + 1] = i
        if seq[#input] ~= i then
            phase = "fail"
            if #seq - 1 > best then best = #seq - 1; st:saveSetting("best", best); st:flush() end
        elseif #input == #seq then
            if #seq > best then best = #seq; st:saveSetting("best", best); st:flush() end
            newRound()
        end
        status(); G.redraw(phase ~= "input")
    end
    reset()
    G = K.game{ title = "Sequence Memory", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Ready", bg = K.C.lgreen, callback = function() if phase == "show" then phase = "input"; status(); G.redraw(true) end end },
          { text = "Restart", callback = function() reset(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_seqmemory", is_doc_only = false }
