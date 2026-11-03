-- Plasma Clouds: Diamond-square fractal clouds in psychedelic or natural palettes; every one is different
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.plasma = function(on_close)
    local K = require("ktkit")
    local st = K.settings("plasma")
    local pal = st:readSetting("pal", 1)
    local seed = os.time()
    local PALS = { "Rainbow", "Sky", "Lava", "Forest", "Candy" }
    local G
    local function colour(v)
        if pal == 1 then local h = v * 6; local i = math.floor(h) % 6; local f = h - math.floor(h); local q, p = math.floor(255 * (1 - f)), math.floor(255 * f); local t = ({ { 255, p, 0 }, { q, 255, 0 }, { 0, 255, p }, { 0, q, 255 }, { p, 0, 255 }, { 255, 0, q } })[i + 1]; return t[1], t[2], t[3]
        elseif pal == 2 then return math.floor(120 + 135 * v), math.floor(170 + 85 * v), 255
        elseif pal == 3 then return 255, math.floor(240 * v * v), math.floor(60 * v)
        elseif pal == 4 then return math.floor(40 + 100 * v), math.floor(90 + 140 * v), math.floor(30 + 60 * v)
        else return 255, math.floor(150 + 100 * v), math.floor(200 + 55 * (1 - v)) end
    end
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        local n = 128
        local m = {}
        for i = 0, n do m[i] = {} end
        m[0][0], m[0][n], m[n][0], m[n][n] = math.random(), math.random(), math.random(), math.random()
        local step, rough = n, 0.6
        while step > 1 do
            local half = step / 2
            for i = half, n, step do for j = half, n, step do
                m[i][j] = (m[i - half][j - half] + m[i - half][j + half] + m[i + half][j - half] + m[i + half][j + half]) / 4 + (math.random() - 0.5) * rough
            end end
            for i = 0, n, half do for j = (i / half) % 2 == 0 and half or 0, n, step do
                local s, c = 0, 0
                for _, d in ipairs({ { -half, 0 }, { half, 0 }, { 0, -half }, { 0, half } }) do local a, b = i + d[1], j + d[2]; if a >= 0 and a <= n and b >= 0 and b <= n and m[a][b] then s = s + m[a][b]; c = c + 1 end end
                m[i][j] = s / c + (math.random() - 0.5) * rough
            end end
            step, rough = half, rough * 0.55
        end
        local mn, mx = math.huge, -math.huge
        for i = 0, n do for j = 0, n do mn = math.min(mn, m[i][j]); mx = math.max(mx, m[i][j]) end end
        local cw, ch = w / n, h / n
        local cache = {}
        for i = 0, n - 1 do for j = 0, n - 1 do
            local v = (m[i][j] - mn) / (mx - mn)
            local q = math.floor(v * 31)
            if not cache[q] then cache[q] = K.rgb(colour(q / 31)) end
            K.fill(bb, x + j * cw, y + i * ch, math.ceil(cw), math.ceil(ch), cache[q])
        end end
        K.seed()
    end
    G = K.game{ title = "Plasma Clouds", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "New", callback = function() seed = os.time() + math.random(1, 9999); G.redraw(true) end },
          { text = "Palette ▶", callback = function() pal = pal % #PALS + 1; st:saveSetting("pal", pal); st:flush(); G.set(PALS[pal]); G.redraw(true) end } } } }
    G.set(PALS[pal]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_plasma", is_doc_only = false }
