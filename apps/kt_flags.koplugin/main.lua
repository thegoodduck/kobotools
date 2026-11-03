-- Flag Quiz: Guess the country from its flag, drawn in colour (stripes, crosses and circles)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.flags = function(on_close)
    local K = require("ktkit")
    K.seed()
    local R, Wt, B, G_, Y, O, K_ = K.C.red, K.WHITE, K.C.blue, K.C.green, K.C.yellow, K.C.orange, K.BLACK
    local NV = K.C.navy
    -- kinds: v = vertical stripes, h = horizontal stripes, c = nordic cross {bg, cross, inner}, d = disc {bg, disc}
    local FLAGS = {
        { "France", "v", { B, Wt, R } }, { "Italy", "v", { G_, Wt, R } }, { "Ireland", "v", { G_, Wt, O } }, { "Belgium", "v", { K_, Y, R } }, { "Romania", "v", { NV, Y, R } },
        { "Mali", "v", { G_, Y, R } }, { "Guinea", "v", { R, Y, G_ } }, { "Nigeria", "v", { G_, Wt, G_ } }, { "Peru", "v", { R, Wt, R } },
        { "Germany", "h", { K_, R, Y } }, { "Netherlands", "h", { R, Wt, B } }, { "Russia", "h", { Wt, B, R } }, { "Austria", "h", { R, Wt, R } }, { "Hungary", "h", { R, Wt, G_ } },
        { "Bulgaria", "h", { Wt, G_, R } }, { "Estonia", "h", { B, K_, Wt } }, { "Lithuania", "h", { Y, G_, R } }, { "Ukraine", "h", { B, Y } }, { "Poland", "h", { Wt, R } },
        { "Indonesia", "h", { R, Wt } }, { "Colombia", "h", { Y, Y, B, R } }, { "Gabon", "h", { G_, Y, B } }, { "Sierra Leone", "h", { G_, Wt, B } }, { "Yemen", "h", { R, Wt, K_ } },
        { "Sweden", "c", { B, Y } }, { "Denmark", "c", { R, Wt } }, { "Finland", "c", { Wt, B } }, { "Norway", "c", { R, Wt, B } }, { "Iceland", "c", { B, Wt, R } },
        { "Japan", "d", { Wt, R } }, { "Bangladesh", "d", { G_, R } }, { "Palau", "d", { K.C.cyan, Y } }, { "Laos", "dh", { R, NV, R, Wt } },
    }
    local st = K.settings("flags")
    local best = st:readSetting("best", 0)
    local q, choices, answered, streak, G
    local function drawFlag(bb, x, y, w, h, f)
        local kind, c = f[2], f[3]
        if kind == "v" then for i, col in ipairs(c) do K.fill(bb, x + math.floor((i - 1) * w / #c), y, math.ceil(w / #c), h, col) end
        elseif kind == "h" then
            local n = #c
            if f[1] == "Colombia" then K.fill(bb, x, y, w, h / 2, Y); K.fill(bb, x, y + h / 2, w, h / 4, B); K.fill(bb, x, y + h * 3 / 4, w, h / 4, R)
            else for i, col in ipairs(c) do K.fill(bb, x, y + math.floor((i - 1) * h / n), w, math.ceil(h / n), col) end end
        elseif kind == "c" then
            K.fill(bb, x, y, w, h, c[1])
            local t = math.floor(h / 5)
            K.fill(bb, x + math.floor(w * 0.3), y, t, h, c[2]); K.fill(bb, x, y + math.floor((h - t) / 2), w, t, c[2])
            if c[3] then local t2 = math.floor(t / 2); K.fill(bb, x + math.floor(w * 0.3) + math.floor(t / 4), y, t2, h, c[3]); K.fill(bb, x, y + math.floor((h - t2) / 2), w, t2, c[3]) end
        elseif kind == "d" then
            K.fill(bb, x, y, w, h, c[1])
            K.circle(bb, x + (f[1] == "Bangladesh" and w * 0.45 or (f[1] == "Palau" and w * 0.42 or w / 2)), y + h / 2, h * 0.3, c[2])
        elseif kind == "dh" then
            K.fill(bb, x, y, w, h, c[1]); K.fill(bb, x, y + h / 4, w, h / 2, c[2]); K.circle(bb, x + w / 2, y + h / 2, h * 0.2, c[4])
        end
        K.border(bb, x, y, w, h, 3, K.BLACK)
    end
    local function nextQ()
        q = FLAGS[math.random(#FLAGS)]
        choices = { q[1] }
        while #choices < 4 do local c = FLAGS[math.random(#FLAGS)][1]; local d = false for _, x in ipairs(choices) do if x == c then d = true end end if not d then choices[#choices + 1] = c end end
        K.shuffle(choices)
        answered = nil
    end
    local function paint(bb, x, y, w, h)
        local fw = math.floor(w * 0.8)
        local fh = math.floor(fw * 0.6)
        drawFlag(bb, x + math.floor((w - fw) / 2), y + 20, fw, fh, q)
        local top = y + fh + 50
        local bh = math.floor((h - (top - y)) / 4)
        for i, c in ipairs(choices) do
            local col = K.WHITE
            if answered then if c == q[1] then col = K.C.lgreen elseif i == answered then col = K.C.lred end end
            K.rbox(bb, x + 20, top + (i - 1) * bh + 5, w - 40, bh - 10, col, K.BLACK, 3, 18)
            K.drawText(bb, c, 38, x + 20, top + (i - 1) * bh + 5, w - 40, bh - 10, K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        if answered then nextQ(); G.redraw(true); return end
        local fh = math.floor(G.bw * 0.8 * 0.6)
        local top = fh + 50
        local bh = math.floor((G.bh - top) / 4)
        local i = math.floor((ty - top) / bh) + 1
        if i < 1 or i > 4 then return end
        answered = i
        if choices[i] == q[1] then streak = streak + 1; if streak > best then best = streak; st:saveSetting("best", best); st:flush() end G.set("Correct! Streak " .. streak .. " — tap to continue")
        else streak = 0; G.set("That was " .. q[1] .. " — tap to continue") end
        G.redraw()
    end
    streak = 0
    nextQ()
    G = K.game{ title = "Flag Quiz", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Skip", callback = function() nextQ(); G.redraw(true) end }, { text = "Best: " .. best, callback = function() K.info("Best streak: " .. best) end } } } }
    G.set("Which country's flag is this?"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_flags", is_doc_only = false }
