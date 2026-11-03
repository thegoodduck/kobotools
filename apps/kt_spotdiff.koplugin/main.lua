-- Spot the Difference: Find the 5 differences between two colourful generated pictures. Endless levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.spotdiff = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("spotdiff")
    local level = st:readSetting("level", 1)
    local shapes, diffs, found, misses, G
    local SHAPES = { "circle", "square", "triangle", "star", "diamond" }
    local L = K.layout(1)
    local PW = L.bw
    local PH = math.floor((L.avail - 20) / 2)
    local function setup()
        math.randomseed(level * 104729)
        shapes = {}
        local n = 14 + level
        for i = 1, n do shapes[i] = { kind = SHAPES[math.random(#SHAPES)], x = math.random(40, PW - 40), y = math.random(40, PH - 40), r = math.random(22, 50), col = math.random(#K.SEQ) } end
        local idx = {}
        for i = 1, n do idx[i] = i end
        K.shuffle(idx)
        diffs = {}
        for k = 1, 5 do
            local i = idx[k]
            local t = math.random(3)
            diffs[k] = { i = i, t = t }
        end
        found, misses = {}, 0
        K.seed()
    end
    local function drawShape(bb, x, y, s, col, kind, r)
        local cx, cy = x + s.x, y + s.y
        if kind == "circle" then K.circle(bb, cx, cy, r, col)
        elseif kind == "square" then K.fill(bb, cx - r, cy - r, 2 * r, 2 * r, col)
        elseif kind == "triangle" then K.poly(bb, { cx, cy - r, cx + r, cy + r, cx - r, cy + r }, col)
        elseif kind == "diamond" then K.poly(bb, { cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy }, col)
        else
            local p = {}
            for k = 0, 9 do local a = k * math.pi / 5 - math.pi / 2; local rr = k % 2 == 0 and r or r * 0.45; p[#p + 1] = cx + rr * math.cos(a); p[#p + 1] = cy + rr * math.sin(a) end
            K.poly(bb, p, col)
        end
    end
    local function paintPic(bb, x, y, second)
        K.fill(bb, x, y, PW, PH, K.C.lyellow)
        K.border(bb, x, y, PW, PH, 3, K.BLACK)
        for i, s in ipairs(shapes) do
            local col, kind, r, hide = K.SEQ[s.col], s.kind, s.r, false
            if second then
                for _, d in ipairs(diffs) do if d.i == i then
                    if d.t == 1 then col = K.SEQ[s.col % #K.SEQ + 1] elseif d.t == 2 then kind = s.kind == "circle" and "square" or "circle" else hide = true end
                end end
            end
            if not hide then drawShape(bb, x, y, s, col, kind, r) end
        end
        for k, d in ipairs(diffs) do if found[k] then local s = shapes[d.i]; K.ring(bb, x + s.x, y + s.y, s.r + 14, K.C.red, 6) end end
    end
    local function nfound() local n = 0 for _ in pairs(found) do n = n + 1 end return n end
    local function status() G.set(nfound() == 5 and ("All 5 found! Level " .. level .. " → Next") or string.format("Level %d   found %d/5   misses %d", level, nfound(), misses)) end
    local function paint(bb, x, y, w, h)
        paintPic(bb, x, y, false)
        paintPic(bb, x, y + PH + 20, true)
    end
    local function tap(tx, ty)
        if nfound() == 5 then return end
        local py = ty > PH + 20 and ty - PH - 20 or ty
        local hit = false
        for k, d in ipairs(diffs) do
            local s = shapes[d.i]
            if not found[k] and (tx - s.x) ^ 2 + (py - s.y) ^ 2 <= (s.r + 24) ^ 2 then found[k] = true; hit = true end
        end
        if not hit then misses = misses + 1 end
        if nfound() == 5 then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(nfound() == 5)
    end
    setup()
    G = K.game{ title = "Spot the Difference", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if nfound() == 5 then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Reveal", callback = function() for k = 1, 5 do found[k] = true end status(); G.redraw() end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_spotdiff", is_doc_only = false }
