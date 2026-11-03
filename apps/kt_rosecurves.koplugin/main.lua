-- Rose Curves: Mathematical roses r = cos(kθ) and Maurer roses: change n and d and watch the petals bloom in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.rosecurves = function(on_close)
    local K = require("ktkit")
    local st = K.settings("rosecurves")
    local s = st:readSetting("s") or { n = 5, d = 3, maurer = 71, mode = 1 }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xFF, 0xFB, 0xF4))
        local cx, cy = x + w / 2, y + h / 2
        local R = math.min(w, h) / 2 - 30
        local k = s.n / s.d
        local turns = (s.d / gcd(s.n, s.d)) * ((s.n * s.d) % 2 == 1 and 1 or 2)
        if s.mode == 2 then
            -- Maurer rose: 361 points stepping by 'maurer' degrees, joined by straight lines
            local prev
            for i = 0, 360 do
                local th = math.rad(i * s.maurer)
                local r = R * math.sin(s.n * th)
                local p = { cx + r * math.cos(th), cy + r * math.sin(th) }
                if prev then K.line(bb, prev[1], prev[2], p[1], p[2], 1, K.C.lblue) end
                prev = p
            end
        end
        local prev
        local N = 1800
        for i = 0, N do
            local th = i / N * math.pi * turns
            local r = R * math.cos(k * th)
            local p = { cx + r * math.cos(th), cy + r * math.sin(th) }
            if prev then K.line(bb, prev[1], prev[2], p[1], p[2], 4, K.SEQ[math.floor(i / N * 6) % 6 + 1]) end
            prev = p
        end
    end
    local function status() G.set(string.format("r = cos(%d/%d · θ)%s", s.n, s.d, s.mode == 2 and (" · Maurer step " .. s.maurer .. "°") or "")) end
    local function set(kk, v) s[kk] = v; save(); status(); G.redraw(true) end
    G = K.game{ title = "Rose Curves", color = K.C.pink, paint = paint, on_close = on_close, rows = {
        { { text = "n −", callback = function() set("n", math.max(1, s.n - 1)) end }, { text = "n +", callback = function() set("n", math.min(12, s.n + 1)) end },
          { text = "d −", callback = function() set("d", math.max(1, s.d - 1)) end }, { text = "d +", callback = function() set("d", math.min(9, s.d + 1)) end } },
        { { text = "Maurer", callback = function() set("mode", s.mode == 1 and 2 or 1) end }, { text = "Step +", callback = function() set("maurer", (s.maurer % 359) + 1) end },
          { text = "Random", callback = function() K.seed(); s.n, s.d, s.maurer = math.random(1, 9), math.random(1, 8), math.random(1, 179); save(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_rosecurves", is_doc_only = false }
