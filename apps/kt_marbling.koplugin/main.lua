-- Paper Marbling: Suminagashi-style marbled paper: drop rings of ink, then comb or swirl them into patterns
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.marbling = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("marbling")
    local drops = {}
    local ops = {}
    local pal = st:readSetting("pal", 1)
    local PALS = { { "Indigo", { K.C.navy, K.C.blue, K.rgb(0xF4, 0xEE, 0xDE) } }, { "Florentine", { K.C.red, K.C.yellow, K.C.navy, K.rgb(0xF4, 0xEE, 0xDE) } }, { "Turkish", { K.C.teal, K.C.orange, K.C.brown, K.rgb(0xF8, 0xF2, 0xE6) } }, { "Pastel", { K.C.lpink, K.C.lblue, K.C.lgreen, K.C.lyellow } } }
    local G
    local function newPaper()
        drops, ops = {}, {}
        local w, h = G.bw, G.bh
        for _ = 1, 26 do drops[#drops + 1] = { math.random() * w, math.random() * h, 90 + math.random() * 200, math.random(1, 4) } end
    end
    -- colour of a point: invert the comb/swirl operations, then find the last drop ring that contains it
    local function colourAt(px, py)
        for k = #ops, 1, -1 do
            local o = ops[k]
            if o.kind == "comb" then px = px - o.amp * math.sin(py / o.wave)
            elseif o.kind == "wave" then py = py - o.amp * math.sin(px / o.wave)
            else
                local dx, dy = px - o.cx, py - o.cy
                local r = math.sqrt(dx * dx + dy * dy)
                local a = -o.amt * math.exp(-r / o.rad)
                local ca, sa = math.cos(a), math.sin(a)
                px, py = o.cx + dx * ca - dy * sa, o.cy + dx * sa + dy * ca
            end
        end
        local P = PALS[pal][2]
        for k = #drops, 1, -1 do
            local d = drops[k]
            local r = math.sqrt((px - d[1]) ^ 2 + (py - d[2]) ^ 2)
            if r < d[3] then return P[(math.floor(r / 14) + d[4]) % #P + 1] end
        end
        return P[#P]
    end
    local function paint(bb, x, y, w, h)
        if #drops == 0 then newPaper() end
        local B = 6
        for py = 0, h - 1, B do
            local px = 0
            local cur = colourAt(px + 3, py + 3)
            local start = 0
            while px < w do
                px = px + B
                local c = px < w and colourAt(px + 3, py + 3)
                if px >= w or c ~= cur then K.fill(bb, x + start, y + py, math.min(px, w) - start, math.min(B, h - py), cur); start = px; cur = c end
            end
        end
    end
    local function tap(tx, ty) drops[#drops + 1] = { tx, ty, 50 + math.random() * 120, math.random(1, 4) }; G.redraw() end
    G = K.game{ title = "Paper Marbling", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Comb", callback = function() ops[#ops + 1] = { kind = "comb", amp = 30 + math.random() * 40, wave = 30 + math.random() * 40 }; G.redraw(true) end },
          { text = "Wave", callback = function() ops[#ops + 1] = { kind = "wave", amp = 30 + math.random() * 40, wave = 50 + math.random() * 60 }; G.redraw(true) end },
          { text = "Swirl", callback = function() ops[#ops + 1] = { kind = "swirl", cx = math.random() * G.bw, cy = math.random() * G.bh, amt = 2 + math.random() * 3, rad = 150 + math.random() * 150 }; G.redraw(true) end },
          { text = "New paper", callback = function() newPaper(); G.redraw(true) end } },
        { { text = "Colours…", callback = function() local o = {} for i, p in ipairs(PALS) do o[i] = p[1] end K.choose("Inks", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.redraw(true) end) end } } } }
    G.set("Tap to drop ink, then comb, wave or swirl"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_marbling", is_doc_only = false }
