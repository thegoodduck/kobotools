-- Dice Probability: Exact odds for any dice roll: sums, highest die, 4d6-drop-lowest, with colour charts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dicestats = function(on_close)
    local K = require("ktkit")
    local st = K.settings("dicestats")
    local s = st:readSetting("s") or { n = 2, sides = 6, mode = 1, target = 7 }
    local MODES = { "Sum of dice", "Highest die", "4d6 drop lowest", "Sum, advantage (best of 2 rolls)" }
    local dist, G
    local function compute()
        local d = {}
        if s.mode == 1 then
            d = { [0] = 1 }
            for _ = 1, s.n do
                local nd = {}
                for t, c in pairs(d) do for f = 1, s.sides do nd[t + f] = (nd[t + f] or 0) + c end end
                d = nd
            end
        elseif s.mode == 2 then
            for k = 1, s.sides do d[k] = (k / s.sides) ^ s.n - ((k - 1) / s.sides) ^ s.n end
        elseif s.mode == 3 then
            for a = 1, 6 do for b = 1, 6 do for c = 1, 6 do for e = 1, 6 do
                local t = a + b + c + e - math.min(a, b, c, e); d[t] = (d[t] or 0) + 1
            end end end end
        else
            local one = { [0] = 1 }
            for _ = 1, s.n do
                local nd = {}
                for t, c in pairs(one) do for f = 1, s.sides do nd[t + f] = (nd[t + f] or 0) + c end end
                one = nd
            end
            local tot, cum = 0, {}
            for _, c in pairs(one) do tot = tot + c end
            local lo, hi = s.n, s.n * s.sides
            local run = 0
            for t = lo, hi do run = run + (one[t] or 0) / tot; cum[t] = run end
            for t = lo, hi do d[t] = cum[t] ^ 2 - (cum[t - 1] or 0) ^ 2 end
        end
        local tot = 0
        for _, c in pairs(d) do tot = tot + c end
        dist = {}
        local keys = {}
        for k in pairs(d) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do dist[#dist + 1] = { k, d[k] / tot } end
    end
    local function stats()
        local mean, var = 0, 0
        for _, e in ipairs(dist) do mean = mean + e[1] * e[2] end
        for _, e in ipairs(dist) do var = var + (e[1] - mean) ^ 2 * e[2] end
        local ge = 0
        for _, e in ipairs(dist) do if e[1] >= s.target then ge = ge + e[2] end end
        return mean, math.sqrt(var), ge
    end
    local function label() return s.mode == 3 and "4d6 drop lowest" or (s.n .. "d" .. s.sides .. " · " .. MODES[s.mode]) end
    local function paint(bb, x, y, w, h)
        local mean, sd, ge = stats()
        K.drawText(bb, label(), 34, x, y + 6, w, 44, K.C.navy, true)
        K.drawText(bb, string.format("mean %s · std dev %s · P(≥ %d) = %s%%", K.fmt(mean, 2), K.fmt(sd, 2), s.target, K.fmt(ge * 100, 2)), 26, x, y + 52, w, 36, K.BLACK)
        local cy, ch = y + 110, h - 200
        local n = #dist
        local mx = 0
        for _, e in ipairs(dist) do mx = math.max(mx, e[2]) end
        local bw = (w - 40) / n
        for i, e in ipairs(dist) do
            local bh = math.floor(ch * e[2] / mx)
            local col = e[1] >= s.target and K.C.green or K.C.lblue
            if e[1] == s.target then col = K.C.orange end
            K.fill(bb, x + 20 + (i - 1) * bw + 1, cy + ch - bh, math.max(1, bw - 2), bh, col)
            if n <= 24 or i % math.ceil(n / 20) == 1 then K.drawText(bb, tostring(e[1]), bw > 40 and 22 or 16, x + 20 + (i - 1) * bw, cy + ch + 4, bw, 28, K.DARK) end
            if n <= 16 then K.drawText(bb, K.fmt(e[2] * 100, 1) .. "%", 16, x + 20 + (i - 1) * bw, cy + ch - bh - 24, bw, 22, K.DARK) end
        end
        K.drawText(bb, "Tap a bar to set the target (green = at least the target)", 22, x, y + h - 50, w, 30, K.GRAY)
    end
    local function tap(tx, ty)
        local n = #dist
        local bw = (G.bw - 40) / n
        local i = math.floor((tx - 20) / bw) + 1
        if dist[i] then s.target = dist[i][1]; st:saveSetting("s", s); st:flush(); G.redraw() end
    end
    local function changed() st:saveSetting("s", s); st:flush(); compute(); G.redraw() end
    compute()
    G = K.game{ title = "Dice Probability", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Dice −", callback = function() s.n = math.max(1, s.n - 1); changed() end }, { text = "Dice +", callback = function() s.n = math.min(12, s.n + 1); changed() end },
          { text = "Sides…", callback = function() local o = { "d4", "d6", "d8", "d10", "d12", "d20", "d100" } K.choose("Die type", o, function(i) s.sides = ({ 4, 6, 8, 10, 12, 20, 100 })[i]; if s.sides == 100 then s.n = math.min(s.n, 3) end changed() end) end },
          { text = "Mode…", callback = function() K.choose("What to measure", MODES, function(i) s.mode = i; changed() end) end } } } }
    G.set("Exact probabilities, computed by counting every outcome"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_dicestats", is_doc_only = false }
